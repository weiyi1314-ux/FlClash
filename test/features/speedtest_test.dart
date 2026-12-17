import 'dart:io';

import 'package:fl_clash/features/speedtest/speedtest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SpeedTestConfig', () {
    test('round-trips JSON and clamps out-of-range values', () {
      const config = SpeedTestConfig(
        downloadUrl: 'https://example.com/down',
        uploadUrl: 'https://example.com/up',
        durationSeconds: 8,
        maxUploadMb: 16,
        showMbps: true,
      );
      expect(SpeedTestConfig.fromJson(config.toJson()), config);

      final fallback = SpeedTestConfig.fromJson(const {
        'downloadUrl': '   ',
        'uploadUrl': '',
        'durationSeconds': 999,
        'maxUploadMb': 0,
        'showMbps': 'invalid',
      });
      expect(fallback, const SpeedTestConfig());

      final migrated = SpeedTestConfig.fromJson(const {
        'downloadUrl': SpeedTestConfig.legacyCloudflareDownloadUrl,
        'uploadUrl': SpeedTestConfig.legacyCloudflareUploadUrl,
      });
      expect(migrated.downloadUrl, SpeedTestConfig.defaultDownloadUrl);
      expect(migrated.uploadUrl, SpeedTestConfig.defaultUploadUrl);
    });
  });

  group('formatSpeedValue', () {
    test('formats MB/s and Mbps consistently', () {
      expect(formatSpeedValue(null, showMbps: false), '--');
      expect(formatSpeedValue(-1, showMbps: false), '--');
      expect(formatSpeedValue(512, showMbps: false), '512 B/s');
      expect(formatSpeedValue(2048, showMbps: false), '2 KB/s');
      expect(formatSpeedValue(2.5 * 1024 * 1024, showMbps: false), '2.5 MB/s');
      expect(
        formatSpeedValue(2.5 * 1024 * 1024, showMbps: false, compact: true),
        '2.5M/s',
      );
      expect(formatSpeedValue(12500000, showMbps: true), '100 Mbps');
      expect(
        formatSpeedValue(1250000, showMbps: true, compact: true),
        '10.0Mbps',
      );
    });
  });

  group('SpeedTestCancelToken', () {
    test('invokes listeners immediately once cancelled', () {
      final token = SpeedTestCancelToken();
      var calls = 0;
      token.addListener(() => calls++);
      token.cancel();
      token.cancel();
      token.addListener(() => calls++);
      expect(token.isCancelled, isTrue);
      expect(calls, 2);
    });
  });

  group('ProxySpeedTester', () {
    test('measures download and upload through a local HTTP proxy', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final payload = List<int>.filled(64 * 1024, 0x41);
      server.listen((request) async {
        if (request.method == 'GET') {
          request.response.statusCode = HttpStatus.ok;
          for (var i = 0; i < 8; i++) {
            request.response.add(payload);
          }
          await request.response.close();
          return;
        }
        await request.drain<void>();
        request.response.statusCode = HttpStatus.ok;
        await request.response.close();
      });

      final tester = ProxySpeedTester();
      final token = SpeedTestCancelToken();
      final result = await tester.measure(
        proxyName: 'LocalNode',
        mixedPort: server.port,
        hostCredential: '',
        config: SpeedTestConfig(
          downloadUrl: 'http://127.0.0.1:${server.port}/down',
          uploadUrl: 'http://127.0.0.1:${server.port}/up',
          durationSeconds: 2,
          maxUploadMb: 1,
        ),
        checkCertificate: false,
        cancelToken: token,
      );

      expect(result.proxyName, 'LocalNode');
      expect(result.hasSpeed, isTrue);
      expect(result.downloadBytesPerSec, greaterThan(0));
      expect(result.uploadBytesPerSec, greaterThan(0));
      expect(result.error, isNull);
    });

    test('falls back to secondary download endpoint on HTTP 429', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final payload = List<int>.filled(64 * 1024, 0x42);
      server.listen((request) async {
        if (request.method == 'GET' && request.uri.path == '/rate-limited') {
          request.response.statusCode = HttpStatus.tooManyRequests;
          await request.response.close();
          return;
        }
        if (request.method == 'GET') {
          request.response.statusCode = HttpStatus.ok;
          for (var i = 0; i < 6; i++) {
            request.response.add(payload);
          }
          await request.response.close();
          return;
        }
        await request.drain<void>();
        request.response.statusCode = HttpStatus.ok;
        await request.response.close();
      });

      final tester = ProxySpeedTester();
      final token = SpeedTestCancelToken();
      final result = await tester.measure(
        proxyName: 'FallbackNode',
        mixedPort: server.port,
        hostCredential: '',
        config: SpeedTestConfig(
          downloadUrl: 'http://127.0.0.1:${server.port}/rate-limited',
          uploadUrl: 'http://127.0.0.1:${server.port}/up',
          durationSeconds: 2,
          maxUploadMb: 1,
        ),
        checkCertificate: false,
        cancelToken: token,
        downloadFallbacks: ['http://127.0.0.1:${server.port}/fallback-down'],
      );

      expect(result.downloadBytesPerSec, greaterThan(0));
      expect(result.uploadBytesPerSec, greaterThan(0));
      expect(result.downloadError, isNull);
      expect(result.error, isNull);
    });
  });
}
