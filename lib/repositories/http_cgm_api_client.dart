import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import '../models/cgm_tick.dart';

/// Typed REST exception raised when an upstream CGM endpoint rejects auth, times out,
/// or is unreachable. Never triggers synthetic/fake glucose fallbacks.
class CgmApiException implements Exception {
  final String message;
  final int? statusCode;

  const CgmApiException(this.message, {this.statusCode});

  bool get isUnauthorized => statusCode == HttpStatus.unauthorized;

  @override
  String toString() => statusCode != null
      ? 'CgmApiException(HTTP $statusCode): $message'
      : 'CgmApiException: $message';
}

/// Top-level helper executed inside [Isolate.run] to decode large 60-day history JSON off the UI thread.
List<CGMTick> _parseHistoryJsonInIsolate(String rawJson) {
  final dynamic decoded = jsonDecode(rawJson);
  final List<dynamic> items;
  if (decoded is Map<String, dynamic>) {
    final rawReadings = decoded['readings'];
    if (rawReadings is! List) {
      throw const FormatException('Expected readings array in history response');
    }
    items = rawReadings;
  } else if (decoded is List) {
    items = decoded;
  } else {
    throw const FormatException('Unexpected JSON format for history payload');
  }

  final ticks = <CGMTick>[];
  for (final item in items) {
    if (item is Map<String, dynamic>) {
      ticks.add(CGMTick.fromJson(item));
    }
  }
  ticks.sort((a, b) => a.timestamp.compareTo(b.timestamp));
  return ticks;
}

/// Production REST client connecting over HTTP/HTTPS to any compatible CGM endpoint
/// using `X-API-Key` header authentication. Completely decoupled from local device implementations.
class HttpCgmApiClient {
  static const Duration connectTimeout = Duration(seconds: 5);
  static const Duration requestTimeout = Duration(seconds: 15);

  /// Verifies endpoint connectivity and API key validity via `GET /v1/health`.
  Future<Map<String, dynamic>> verifyConnection({
    required String baseUrl,
    required String apiKey,
  }) async {
    final raw = await _executeRequest(
      method: 'GET',
      uri: _buildUri(baseUrl, '/v1/health'),
      apiKey: apiKey,
    );
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw const CgmApiException('Unexpected health response format');
  }

  /// Downloads trailing [days] (up to 60 days) of 5-minute CGM history via `GET /v1/history`
  /// and parses all records in a background isolate to preserve 60 FPS UI animations.
  Future<List<CGMTick>> fetchHistory({
    required String baseUrl,
    required String apiKey,
    int days = 60,
  }) async {
    final raw = await _executeRequest(
      method: 'GET',
      uri: _buildUri(baseUrl, '/v1/history', queryParameters: {'days': '$days'}),
      apiKey: apiKey,
    );
    return Isolate.run(() => _parseHistoryJsonInIsolate(raw));
  }

  /// Polls the latest 5-minute reading from `GET /v1/latest`.
  Future<CGMTick> fetchLatest({
    required String baseUrl,
    required String apiKey,
  }) async {
    final raw = await _executeRequest(
      method: 'GET',
      uri: _buildUri(baseUrl, '/v1/latest'),
      apiKey: apiKey,
    );
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return CGMTick.fromJson(decoded);
    }
    throw const CgmApiException('Unexpected latest reading format');
  }

  /// Submits meal carbohydrates (g) and bolus insulin (U) to `POST /v1/events`.
  /// Gracefully ignores 404/405 responses when connected to read-only external servers.
  Future<void> postEvent({
    required String baseUrl,
    required String apiKey,
    required double carbs,
    required double bolus,
  }) async {
    try {
      await _executeRequest(
        method: 'POST',
        uri: _buildUri(baseUrl, '/v1/events'),
        apiKey: apiKey,
        body: {'carbs': carbs, 'bolus': bolus},
      );
    } on CgmApiException catch (e) {
      if (e.statusCode == HttpStatus.notFound || e.statusCode == HttpStatus.methodNotAllowed) {
        return;
      }
      rethrow;
    }
  }

  /// Sends device pace or diagnostic control commands to `POST /v1/control`.
  Future<void> postControl({
    required String baseUrl,
    required String apiKey,
    required Map<String, dynamic> payload,
  }) async {
    await _executeRequest(
      method: 'POST',
      uri: _buildUri(baseUrl, '/v1/control'),
      apiKey: apiKey,
      body: payload,
    );
  }

  Uri _buildUri(String baseUrl, String path, {Map<String, String>? queryParameters}) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final parsed = Uri.parse('$trimmed$path');
    if (queryParameters == null || queryParameters.isEmpty) {
      return parsed;
    }
    return parsed.replace(queryParameters: queryParameters);
  }

  Future<String> _executeRequest({
    required String method,
    required Uri uri,
    required String apiKey,
    Map<String, dynamic>? body,
  }) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final HttpClientRequest request = await client
          .openUrl(method, uri)
          .timeout(connectTimeout);

      request.headers.set('X-API-Key', apiKey.trim());
      request.headers.set('Accept', 'application/json');

      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }

      final HttpClientResponse response = await request.close().timeout(requestTimeout);
      final String responseBody = await utf8.decoder.bind(response).join().timeout(requestTimeout);

      if (response.statusCode == HttpStatus.unauthorized) {
        throw const CgmApiException(
          'Authentication failed: Invalid or missing X-API-Key',
          statusCode: HttpStatus.unauthorized,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CgmApiException(
          'Server returned HTTP ${response.statusCode}: $responseBody',
          statusCode: response.statusCode,
        );
      }

      return responseBody;
    } on CgmApiException {
      rethrow;
    } on TimeoutException {
      throw const CgmApiException('Request timed out reaching CGM endpoint');
    } on SocketException catch (e) {
      throw CgmApiException('Unable to reach CGM endpoint (${e.message})');
    } on FormatException catch (e) {
      throw CgmApiException('Malformed server payload (${e.message})');
    } finally {
      client.close(force: true);
    }
  }
}
