import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuro_cgm/repositories/http_cgm_api_client.dart';
import 'package:neuro_cgm/virtual_device/virtual_cgm_server.dart';

void main() {
  group('Production HttpCgmApiClient Tests', () {
    late VirtualCgmServer server;
    late HttpCgmApiClient client;

    setUp(() async {
      server = VirtualCgmServer();
      await server.start(port: 0);
      client = HttpCgmApiClient();
    });

    tearDown(() async {
      await server.stop();
    });

    test('1. Full REST Lifecycle: verifyConnection, fetchHistory (17,280 via isolate), fetchLatest, postEvent, postControl', () async {
      final health = await client.verifyConnection(
        baseUrl: server.baseUrl,
        apiKey: server.apiKey,
      );
      expect(health['status'], equals('ok'));
      expect(health['preloaded_days'], equals(60));

      final history = await client.fetchHistory(
        baseUrl: server.baseUrl,
        apiKey: server.apiKey,
        days: 60,
      );
      expect(history.length, equals(17280));
      expect(history.first.timestamp.isBefore(history.last.timestamp), isTrue);

      final latest = await client.fetchLatest(
        baseUrl: server.baseUrl,
        apiKey: server.apiKey,
      );
      expect(latest.timestamp, equals(history.last.timestamp));

      await client.postEvent(
        baseUrl: server.baseUrl,
        apiKey: server.apiKey,
        carbs: 45.0,
        bolus: 3.0,
      );

      await client.postControl(
        baseUrl: server.baseUrl,
        apiKey: server.apiKey,
        payload: {'action': 'set_pace', 'pace_seconds': 5},
      );
      expect(server.paceSeconds, equals(5));
    });

    test('2. Wrong X-API-Key throws typed CgmApiException with statusCode 401', () async {
      expect(
        () => client.verifyConnection(baseUrl: server.baseUrl, apiKey: 'wrong_token'),
        throwsA(
          isA<CgmApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue),
        ),
      );
    });

    test('3. Unreachable port throws CgmApiException without synthesizing fake glucose', () async {
      // Bind an ephemeral socket and immediately close it to guarantee an unused closed port
      final sock = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = sock.port;
      await sock.close();

      expect(
        () => client.fetchLatest(baseUrl: 'http://127.0.0.1:$deadPort', apiKey: 'any'),
        throwsA(isA<CgmApiException>()),
      );
    });
  });
}
