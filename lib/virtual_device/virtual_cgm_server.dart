import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import '../models/cgm_tick.dart';

/// Isolated loopback HTTP REST server emulating a standalone CGM transmitter API.
///
/// Pre-loads 60 days (17,280 5-minute readings) on startup, enforces strict `X-API-Key`
/// authentication, binds exclusively to `127.0.0.1`, and supports a 5-second
/// Fast-Forward prototype clock alongside real-time 5-minute pacing.
class VirtualCgmServer {
  static const int preloadedDays = 60;
  static const int readingsPerDay = 288; // 24 * 12 (5-min intervals)
  static const int preloadedCount = preloadedDays * readingsPerDay; // 17,280
  static const String deviceId = 'VCGM-SIM-01';

  HttpServer? _server;
  Timer? _paceTimer;
  String _apiKey = '';
  int _port = 8787;
  int _paceSeconds = 300;
  bool _isRunning = false;

  final List<CGMTick> _readings = <CGMTick>[];
  final math.Random _rng = math.Random();

  // Simplified insulin/carb momentum state for continuous live updates
  double _currentGlucose = 128.0;
  double _activeInsulinPool = 0.0;
  double _activeCarbPool = 0.0;
  double _pendingBolusPulse = 0.0;
  double _pendingCarbPulse = 0.0;
  late DateTime _simulatedClock;

  bool get isRunning => _isRunning;
  String get apiKey => _apiKey;
  int get port => _server?.port ?? _port;
  int get paceSeconds => _paceSeconds;
  String get baseUrl => 'http://127.0.0.1:$port';
  int get totalReadings => _readings.length;

  /// Boots the HTTP server on `127.0.0.1`, generates 60 days of history, and starts pacing.
  Future<void> start({int port = 8787, String? apiKey}) async {
    if (_isRunning) return;

    _apiKey = (apiKey != null && apiKey.isNotEmpty) ? apiKey : _generateApiKey();
    _paceSeconds = 300;
    _generateSixtyDayHistory();

    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      if (port == 0) rethrow;
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }

    _port = _server!.port;
    _isRunning = true;
    _server!.listen(_handleRequest, cancelOnError: false);
    _restartPaceTimer();
  }

  /// Cleanly terminates the HTTP server and cancels active simulation timers.
  Future<void> stop() async {
    _isRunning = false;
    _paceTimer?.cancel();
    _paceTimer = null;
    await _server?.close(force: true);
    _server = null;
  }

  String _generateApiKey() {
    final secure = math.Random.secure();
    const hexChars = '0123456789abcdef';
    final buf = StringBuffer('ncgm_live_');
    for (int i = 0; i < 24; i++) {
      buf.write(hexChars[secure.nextInt(hexChars.length)]);
    }
    return buf.toString();
  }

  /// Deterministically generates 60 days (17,280 5-min ticks) with circadian dawn
  /// curves, daily meals/boluses, occasional hyperglycemia (> 185) and dips (< 72).
  void _generateSixtyDayHistory() {
    _readings.clear();
    final genRng = math.Random(20250601);
    final DateTime now = DateTime.now();
    // Align cleanly on 5-minute boundary ending near now
    final DateTime endTime = DateTime.fromMillisecondsSinceEpoch(
      (now.millisecondsSinceEpoch ~/ 300000) * 300000,
    );
    final DateTime startTime = endTime.subtract(const Duration(minutes: (preloadedCount - 1) * 5));

    double glucose = 132.0;
    double insPool = 0.0;
    double carbPool = 0.0;

    for (int i = 0; i < preloadedCount; i++) {
      final ts = startTime.add(Duration(minutes: i * 5));
      final int dayIndex = i ~/ readingsPerDay;
      final int tickOfDay = i % readingsPerDay; // 0..287 (5-min steps)

      double bolus = 0.0;
      double carbs = 0.0;

      // Breakfast (~07:30-08:15), Lunch (~12:30-13:15), Dinner (~18:30-19:30)
      final int breakfastSlot = 90 + ((dayIndex * 7) % 9);
      final int lunchSlot = 150 + ((dayIndex * 11) % 9);
      final int dinnerSlot = 222 + ((dayIndex * 13) % 12);

      if (tickOfDay == breakfastSlot) {
        carbs = 40.0 + (dayIndex % 4) * 10.0; // 40..70g
        bolus = (dayIndex % 5 == 0) ? 2.2 : (carbs / 6.4);
      } else if (tickOfDay == lunchSlot) {
        carbs = 50.0 + (dayIndex % 5) * 8.0; // 50..82g
        bolus = (dayIndex % 4 == 0) ? (carbs / 5.0) + 1.5 : (carbs / 6.5);
      } else if (tickOfDay == dinnerSlot) {
        carbs = 45.0 + (dayIndex % 4) * 10.0; // 45..75g
        bolus = (dayIndex % 6 == 0) ? 2.0 : (carbs / 6.5);
      } else if (dayIndex % 5 == 2 && tickOfDay == 28) {
        // Occasional nocturnal post-correction dip (< 72 mg/dL)
        bolus = 3.0;
      }

      if (bolus > 0) {
        bolus = double.parse(bolus.toStringAsFixed(1));
        insPool += bolus;
      }
      if (carbs > 0) {
        carbs = double.parse(carbs.toStringAsFixed(1));
        carbPool += carbs;
      }

      // Circadian dawn & weekly metabolic variability keeping cohort mean ~140 mg/dL and std ~38 mg/dL
      final double dailyTarget = 138.0 +
          math.sin(2.0 * math.pi * tickOfDay / readingsPerDay) * 28.0 +
          math.cos(2.0 * math.pi * dayIndex / 7.0) * 14.0;

      // Simplified insulin/carb momentum update
      final double insPull = insPool * 4.3;
      insPool *= 0.86;

      final double carbPush = carbPool * 0.50;
      carbPool *= 0.89;

      final double drift = (dailyTarget - glucose) * 0.045;
      final double noise = (genRng.nextDouble() - 0.5) * 4.0;

      glucose = (glucose + carbPush - insPull + drift + noise).clamp(45.0, 340.0);

      _readings.add(
        CGMTick(
          timestamp: ts,
          cgm: double.parse(glucose.toStringAsFixed(1)),
          bolus: bolus,
          carbs: carbs,
          basal: 1.05,
        ),
      );
    }

    _currentGlucose = glucose;
    _activeInsulinPool = insPool;
    _activeCarbPool = carbPool;
    _pendingBolusPulse = 0.0;
    _pendingCarbPulse = 0.0;
    _simulatedClock = endTime;
  }

  void _restartPaceTimer() {
    _paceTimer?.cancel();
    if (!_isRunning) return;
    _paceTimer = Timer.periodic(Duration(seconds: _paceSeconds), (_) {
      _advanceFiveMinutes();
    });
  }

  /// Advances the simulated sensor clock by exactly +5 simulated minutes and appends one reading.
  CGMTick _advanceFiveMinutes() {
    _simulatedClock = _simulatedClock.add(const Duration(minutes: 5));

    final double insPull = _activeInsulinPool * 4.2;
    _activeInsulinPool *= 0.85;

    final double carbPush = _activeCarbPool * 0.48;
    _activeCarbPool *= 0.88;

    const double baselineTarget = 118.0;
    final double homeostasis = (baselineTarget - _currentGlucose) * 0.04;
    final double noise = (_rng.nextDouble() - 0.5) * 2.4;

    _currentGlucose = (_currentGlucose + carbPush - insPull + homeostasis + noise).clamp(45.0, 340.0);

    final tick = CGMTick(
      timestamp: _simulatedClock,
      cgm: double.parse(_currentGlucose.toStringAsFixed(1)),
      bolus: double.parse(_pendingBolusPulse.toStringAsFixed(1)),
      carbs: double.parse(_pendingCarbPulse.toStringAsFixed(1)),
      basal: 1.05,
    );

    _pendingBolusPulse = 0.0;
    _pendingCarbPulse = 0.0;

    _readings.add(tick);
    if (_readings.length > preloadedCount + 576) {
      _readings.removeAt(0);
    }
    return tick;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final headerKey = request.headers.value('x-api-key');
      if (headerKey == null || headerKey != _apiKey) {
        await _sendJson(request.response, HttpStatus.unauthorized, {
          'error': 'Invalid or missing X-API-Key',
        });
        return;
      }

      final path = request.uri.path;
      final method = request.method.toUpperCase();

      if (method == 'GET' && path == '/v1/health') {
        await _sendJson(request.response, HttpStatus.ok, {
          'status': 'ok',
          'device_id': deviceId,
          'sampling_interval_sec': 300,
          'pace_seconds': _paceSeconds,
          'preloaded_days': preloadedDays,
          'total_readings': _readings.length,
        });
        return;
      }

      if (method == 'GET' && path == '/v1/latest') {
        await _sendJson(request.response, HttpStatus.ok, _readings.last.toJson());
        return;
      }

      if (method == 'GET' && path == '/v1/history') {
        final daysParam = int.tryParse(request.uri.queryParameters['days'] ?? '60') ?? 60;
        final int clampedDays = daysParam.clamp(1, 60);
        final int requestedCount = math.min(clampedDays * readingsPerDay, _readings.length);
        final int startIndex = _readings.length - requestedCount;

        // Build compact JSON cleanly to keep 17,280-tick responses sub-50ms over loopback
        final buf = StringBuffer()
          ..write('{"device_id":"$deviceId","days":$clampedDays,"count":$requestedCount,"readings":[');
        for (int i = startIndex; i < _readings.length; i++) {
          if (i > startIndex) buf.write(',');
          final r = _readings[i];
          buf.write(
            '{"timestamp_ms":${r.timestamp.millisecondsSinceEpoch},'
            '"cgm":${r.cgm},'
            '"bolus":${r.bolus},'
            '"carbs":${r.carbs},'
            '"basal":${r.basal}}',
          );
        }
        buf.write(']}');

        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(buf.toString());
        await request.response.close();
        return;
      }

      if (method == 'POST' && path == '/v1/events') {
        final body = await _readJsonBody(request);
        final double carbs = (body['carbs'] as num? ?? 0.0).toDouble();
        final double bolus = (body['bolus'] as num? ?? 0.0).toDouble();
        if (carbs < 0 || bolus < 0) {
          await _sendJson(request.response, HttpStatus.badRequest, {'error': 'Negative doses not allowed'});
          return;
        }
        if (carbs > 0) {
          _activeCarbPool += carbs;
          _pendingCarbPulse += carbs;
        }
        if (bolus > 0) {
          _activeInsulinPool += bolus;
          _pendingBolusPulse += bolus;
        }
        await _sendJson(request.response, HttpStatus.ok, {
          'status': 'accepted',
          'carbs': carbs,
          'bolus': bolus,
        });
        return;
      }

      if (method == 'POST' && path == '/v1/control') {
        final body = await _readJsonBody(request);
        final String action = (body['action'] as String? ?? '').trim();

        switch (action) {
          case 'set_pace':
            final int pace = (body['pace_seconds'] as num? ?? 300).toInt();
            _paceSeconds = (pace == 5) ? 5 : 300;
            _restartPaceTimer();
            await _sendJson(request.response, HttpStatus.ok, {
              'status': 'ok',
              'pace_seconds': _paceSeconds,
            });
            return;

          case 'step':
            final tick = _advanceFiveMinutes();
            _restartPaceTimer();
            await _sendJson(request.response, HttpStatus.ok, tick.toJson());
            return;

          case 'induce_hypo':
            _activeCarbPool = 0.0;
            _activeInsulinPool += 5.5;
            _pendingBolusPulse += 5.5;
            await _sendJson(request.response, HttpStatus.ok, {'status': 'ok', 'scenario': 'induce_hypo'});
            return;

          case 'induce_hyper':
            _activeInsulinPool = 0.0;
            _activeCarbPool += 80.0;
            _pendingCarbPulse += 80.0;
            await _sendJson(request.response, HttpStatus.ok, {'status': 'ok', 'scenario': 'induce_hyper'});
            return;

          case 'reset_normal':
            _activeInsulinPool *= 0.1;
            _activeCarbPool *= 0.1;
            _currentGlucose = (_currentGlucose * 0.4) + (115.0 * 0.6);
            await _sendJson(request.response, HttpStatus.ok, {'status': 'ok', 'scenario': 'reset_normal'});
            return;

          default:
            await _sendJson(request.response, HttpStatus.badRequest, {'error': 'Unknown control action: $action'});
            return;
        }
      }

      await _sendJson(request.response, HttpStatus.notFound, {'error': 'Endpoint not found'});
    } catch (e) {
      try {
        await _sendJson(request.response, HttpStatus.internalServerError, {'error': e.toString()});
      } catch (_) {
        // Response already closed
      }
    }
  }

  Future<Map<String, dynamic>> _readJsonBody(HttpRequest request) async {
    final raw = await utf8.decoder.bind(request).join();
    if (raw.trim().isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    throw const FormatException('Expected JSON object body');
  }

  Future<void> _sendJson(HttpResponse response, int statusCode, Map<String, dynamic> data) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(data));
    await response.close();
  }
}
