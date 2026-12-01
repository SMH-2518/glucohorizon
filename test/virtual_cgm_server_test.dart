import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuro_cgm/virtual_device/virtual_cgm_server.dart';

void main() {
  group('Loopback Virtual CGM HTTP Server & 60-Day History Tests', () {
    late VirtualCgmServer server;

    setUp(() async {
      server = VirtualCgmServer();
      await server.start(port: 0);
    });

    tearDown(() async {
      await server.stop();
    });

    Future<({int statusCode, String body})> rawRequest(
      String method,
      String path, {
      String? apiKey,
      Map<String, dynamic>? jsonBody,
    }) async {
      final client = HttpClient();
      try {
        final req = await client.openUrl(method, Uri.parse('${server.baseUrl}$path'));
        if (apiKey != null) {
          req.headers.set('X-API-Key', apiKey);
        }
        if (jsonBody != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(jsonBody));
        }
        final res = await req.close();
        final body = await utf8.decoder.bind(res).join();
        return (statusCode: res.statusCode, body: body);
      } finally {
        client.close(force: true);
      }
    }

    test('1. Strict X-API-Key Auth: missing or invalid keys return HTTP 401 on ALL endpoints', () async {
      final checks = [
        ('GET', '/v1/health', null),
        ('GET', '/v1/history?days=60', null),
        ('GET', '/v1/latest', null),
        ('POST', '/v1/events', {'carbs': 30, 'bolus': 2}),
        ('POST', '/v1/control', {'action': 'step'}),
      ];

      for (final (method, path, body) in checks) {
        final noKey = await rawRequest(method, path, jsonBody: body);
        expect(noKey.statusCode, equals(401), reason: '$method $path without key must return 401');

        final wrongKey = await rawRequest(method, path, apiKey: 'invalid_key_123', jsonBody: body);
        expect(wrongKey.statusCode, equals(401), reason: '$method $path with wrong key must return 401');
      }
    });

    test('2. Pre-Loaded 60-Day History Proof: 17,280 5-min readings spanning ~60 days within [40, 350]', () async {
      final res = await rawRequest('GET', '/v1/history?days=60', apiKey: server.apiKey);
      expect(res.statusCode, equals(200));

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      expect(data['days'], equals(60));
      expect(data['count'], equals(17280));

      final readings = data['readings'] as List<dynamic>;
      expect(readings.length, equals(17280));

      int? prevTs;
      for (final item in readings) {
        final map = item as Map<String, dynamic>;
        final ts = map['timestamp_ms'] as int;
        final cgm = (map['cgm'] as num).toDouble();

        expect(cgm.isFinite, isTrue);
        expect(cgm >= 40.0 && cgm <= 350.0, isTrue, reason: 'CGM $cgm out of range [40, 350]');

        if (prevTs != null) {
          expect(ts - prevTs, equals(300000), reason: 'Timestamps must increase by exact 5-minute steps');
        }
        prevTs = ts;
      }

      final firstTs = (readings.first as Map<String, dynamic>)['timestamp_ms'] as int;
      final lastTs = (readings.last as Map<String, dynamic>)['timestamp_ms'] as int;
      final spanDays = (lastTs - firstTs) / (1000 * 60 * 60 * 24);
      expect(spanDays, greaterThan(59.9));
    });

    test('3. Fast-Forward Pace & Scenario Controls update /v1/health, clock (+5m), and glucose physics', () async {
      // Switch pace to 5s Fast-Forward
      final paceRes = await rawRequest(
        'POST',
        '/v1/control',
        apiKey: server.apiKey,
        jsonBody: {'action': 'set_pace', 'pace_seconds': 5},
      );
      expect(paceRes.statusCode, equals(200));

      final healthRes = await rawRequest('GET', '/v1/health', apiKey: server.apiKey);
      final health = jsonDecode(healthRes.body) as Map<String, dynamic>;
      expect(health['pace_seconds'], equals(5));

      final latestBefore = jsonDecode((await rawRequest('GET', '/v1/latest', apiKey: server.apiKey)).body) as Map<String, dynamic>;
      final tsBefore = latestBefore['timestamp_ms'] as int;

      // Step immediately (+5 simulated minutes)
      final stepRes = await rawRequest('POST', '/v1/control', apiKey: server.apiKey, jsonBody: {'action': 'step'});
      expect(stepRes.statusCode, equals(200));
      final latestAfter = jsonDecode((await rawRequest('GET', '/v1/latest', apiKey: server.apiKey)).body) as Map<String, dynamic>;
      expect((latestAfter['timestamp_ms'] as int) - tsBefore, equals(300000));

      // Verify induce_hypo drops glucose sharply over 10 steps
      await rawRequest('POST', '/v1/control', apiKey: server.apiKey, jsonBody: {'action': 'reset_normal'});
      for (int i = 0; i < 3; i++) {
        await rawRequest('POST', '/v1/control', apiKey: server.apiKey, jsonBody: {'action': 'step'});
      }
      await rawRequest('POST', '/v1/control', apiKey: server.apiKey, jsonBody: {'action': 'induce_hypo'});
      double minHypo = 999.0;
      for (int i = 0; i < 10; i++) {
        final s = jsonDecode((await rawRequest('POST', '/v1/control', apiKey: server.apiKey, jsonBody: {'action': 'step'})).body) as Map<String, dynamic>;
        final c = (s['cgm'] as num).toDouble();
        if (c < minHypo) minHypo = c;
      }
      expect(minHypo, lessThan(80.0));

      // Verify induce_hyper pushes glucose above 180 over 10 steps
      await rawRequest('POST', '/v1/control', apiKey: server.apiKey, jsonBody: {'action': 'reset_normal'});
      await rawRequest('POST', '/v1/control', apiKey: server.apiKey, jsonBody: {'action': 'induce_hyper'});
      double maxHyper = 0.0;
      for (int i = 0; i < 10; i++) {
        final s = jsonDecode((await rawRequest('POST', '/v1/control', apiKey: server.apiKey, jsonBody: {'action': 'step'})).body) as Map<String, dynamic>;
        final c = (s['cgm'] as num).toDouble();
        if (c > maxHyper) maxHyper = c;
      }
      expect(maxHyper, greaterThan(180.0));
    });
  });
}
