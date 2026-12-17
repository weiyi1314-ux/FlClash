import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:flutter/foundation.dart';

import 'speed_test_model.dart';

class SpeedTestCancelledException implements Exception {
  const SpeedTestCancelledException();
}

class SpeedTestCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }
}

typedef SpeedProgressCallback = void Function(SpeedTestProgress progress);

class ProxySpeedTester {
  static const _warmupMs = 300;
  static const _progressIntervalMs = 200;
  static const _uploadChunkSize = 64 * 1024;
  static const _probeUploadBytes = 512 * 1024;
  static const _minMainUploadBytes = 1024 * 1024;
  static const _minPartialDownloadBytes = 32 * 1024;

  static final Uint8List _uploadChunk = _buildUploadChunk();

  static Uint8List _buildUploadChunk() {
    final data = Uint8List(_uploadChunkSize);
    for (var i = 0; i < data.length; i++) {
      data[i] = (i * 31 + 17) & 0xFF;
    }
    return data;
  }

  Future<ProxySpeedResult> measure({
    required String proxyName,
    required int mixedPort,
    required String hostCredential,
    required SpeedTestConfig config,
    required bool checkCertificate,
    required SpeedTestCancelToken cancelToken,
    SpeedProgressCallback? onProgress,
    List<String>? downloadFallbacks,
    List<String>? uploadFallbacks,
  }) async {
    final client = _createClient(
      mixedPort: mixedPort,
      hostCredential: hostCredential,
      checkCertificate: checkCertificate,
      durationSeconds: config.durationSeconds,
    );
    void abort() => client.close(force: true);
    cancelToken.addListener(abort);
    try {
      onProgress?.call(
        const SpeedTestProgress(phase: SpeedTestPhase.downloading),
      );
      final downloadCandidates = _buildCandidates(
        primary: config.downloadUrl,
        builtInFallbacks:
            downloadFallbacks ?? SpeedTestConfig.fallbackDownloadUrls,
        isBuiltInPrimary:
            downloadFallbacks != null ||
            _isBuiltInDownloadUrl(config.downloadUrl),
      );
      final download = await _measureDownloadWithFallback(
        client: client,
        urls: downloadCandidates,
        duration: Duration(seconds: config.durationSeconds),
        cancelToken: cancelToken,
        onSample: (bps) => onProgress?.call(
          SpeedTestProgress(
            phase: SpeedTestPhase.downloading,
            downloadBytesPerSec: bps,
          ),
        ),
      );
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      onProgress?.call(
        SpeedTestProgress(
          phase: SpeedTestPhase.uploading,
          downloadBytesPerSec: download.bytesPerSec,
        ),
      );
      final uploadCandidates = _buildCandidates(
        primary: config.uploadUrl,
        builtInFallbacks: uploadFallbacks ?? SpeedTestConfig.fallbackUploadUrls,
        isBuiltInPrimary:
            uploadFallbacks != null || _isBuiltInUploadUrl(config.uploadUrl),
      );
      final upload = await _measureUploadWithFallback(
        client: client,
        urls: uploadCandidates,
        duration: Duration(seconds: config.durationSeconds),
        maxBytes: config.maxUploadMb * 1024 * 1024,
        cancelToken: cancelToken,
        onSample: (bps) => onProgress?.call(
          SpeedTestProgress(
            phase: SpeedTestPhase.uploading,
            downloadBytesPerSec: download.bytesPerSec,
            uploadBytesPerSec: bps,
          ),
        ),
      );
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      final error = download.bytesPerSec == null && upload.bytesPerSec == null
          ? (download.error ?? upload.error ?? 'failed')
          : null;
      return ProxySpeedResult(
        proxyName: proxyName,
        downloadBytesPerSec: download.bytesPerSec,
        uploadBytesPerSec: upload.bytesPerSec,
        latencyMs: download.latencyMs,
        testedAt: DateTime.now(),
        error: error,
        downloadError: download.bytesPerSec == null ? download.error : null,
        uploadError: upload.bytesPerSec == null ? upload.error : null,
      );
    } on SpeedTestCancelledException {
      rethrow;
    } catch (error) {
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      return ProxySpeedResult(
        proxyName: proxyName,
        testedAt: DateTime.now(),
        error: error.toString(),
      );
    } finally {
      cancelToken.removeListener(abort);
      client.close(force: true);
    }
  }

  bool _isBuiltInDownloadUrl(String url) =>
      url == SpeedTestConfig.legacyCloudflareDownloadUrl ||
      SpeedTestConfig.fallbackDownloadUrls.contains(url);

  bool _isBuiltInUploadUrl(String url) =>
      SpeedTestConfig.fallbackUploadUrls.contains(url);

  List<String> _buildCandidates({
    required String primary,
    required List<String> builtInFallbacks,
    required bool isBuiltInPrimary,
  }) {
    final trimmed = primary.trim();
    if (!isBuiltInPrimary) {
      return [trimmed];
    }
    return [
      trimmed,
      for (final url in builtInFallbacks)
        if (url != trimmed) url,
    ];
  }

  HttpClient _createClient({
    required int mixedPort,
    required String hostCredential,
    required bool checkCertificate,
    required int durationSeconds,
  }) {
    final userInfo = hostCredential.isNotEmpty ? '$hostCredential@' : '';
    final proxy = 'PROXY $userInfo$localhost:$mixedPort';
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = Duration(seconds: (durationSeconds + 4).clamp(8, 15))
      ..idleTimeout = const Duration(seconds: 3)
      ..userAgent = browserUa
      ..findProxy = (_) => proxy;
    if (!checkCertificate) {
      client.badCertificateCallback = (_, _, _) => true;
    }
    return client;
  }

  void _applyRequestHeaders(HttpClientRequest request, Uri uri) {
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    if (uri.host == 'speed.cloudflare.com') {
      request.headers.set(HttpHeaders.refererHeader, 'https://speed.cloudflare.com/');
      request.headers.set('Origin', 'https://speed.cloudflare.com');
    }
  }

  Future<({double? bytesPerSec, int? latencyMs, String? error})>
  _measureDownloadWithFallback({
    required HttpClient client,
    required List<String> urls,
    required Duration duration,
    required SpeedTestCancelToken cancelToken,
    required ValueChanged<double> onSample,
  }) async {
    ({double? bytesPerSec, int? latencyMs, String? error}) last = (
      bytesPerSec: null,
      latencyMs: null,
      error: 'no download url',
    );
    for (final url in urls) {
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      final attempt = await _measureDownload(
        client: client,
        url: url,
        duration: duration,
        cancelToken: cancelToken,
        onSample: onSample,
      );
      if (attempt.bytesPerSec != null && attempt.bytesPerSec! > 0) {
        return attempt;
      }
      last = attempt;
    }
    return last;
  }

  Future<({double? bytesPerSec, String? error})> _measureUploadWithFallback({
    required HttpClient client,
    required List<String> urls,
    required Duration duration,
    required int maxBytes,
    required SpeedTestCancelToken cancelToken,
    required ValueChanged<double> onSample,
  }) async {
    ({double? bytesPerSec, String? error}) last = (
      bytesPerSec: null,
      error: 'no upload url',
    );
    for (final url in urls) {
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      final attempt = await _measureUpload(
        client: client,
        url: url,
        duration: duration,
        maxBytes: maxBytes,
        cancelToken: cancelToken,
        onSample: onSample,
      );
      if (attempt.bytesPerSec != null && attempt.bytesPerSec! > 0) {
        return attempt;
      }
      last = attempt;
    }
    return last;
  }

  Future<({double? bytesPerSec, int? latencyMs, String? error})>
  _measureDownload({
    required HttpClient client,
    required String url,
    required Duration duration,
    required SpeedTestCancelToken cancelToken,
    required ValueChanged<double> onSample,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      return (bytesPerSec: null, latencyMs: null, error: 'invalid download url');
    }
    final connectTimeout = Duration(
      seconds: (duration.inSeconds + 4).clamp(8, 15),
    );
    try {
      final connectWatch = Stopwatch()..start();
      final request = await client.getUrl(uri).timeout(connectTimeout);
      _applyRequestHeaders(request, uri);
      final response = await request.close().timeout(connectTimeout);
      final latencyMs = connectWatch.elapsedMilliseconds;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>().timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
        return (
          bytesPerSec: null,
          latencyMs: latencyMs,
          error: 'HTTP ${response.statusCode}',
        );
      }
      final stream = await _readDownloadStream(
        response: response,
        duration: duration,
        cancelToken: cancelToken,
        onSample: onSample,
      );
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      return (
        bytesPerSec: stream.bytesPerSec,
        latencyMs: latencyMs,
        error: stream.error,
      );
    } on SpeedTestCancelledException {
      rethrow;
    } catch (error) {
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      return (bytesPerSec: null, latencyMs: null, error: error.toString());
    }
  }

  Future<({double? bytesPerSec, String? error})> _readDownloadStream({
    required HttpClientResponse response,
    required Duration duration,
    required SpeedTestCancelToken cancelToken,
    required ValueChanged<double> onSample,
  }) async {
    final transferWatch = Stopwatch()..start();
    var totalBytes = 0;
    var warmupBytes = 0;
    var warmupMicros = 0;
    var warmed = false;
    var lastEmitMs = 0;
    String? streamError;
    final completer = Completer<void>();
    late final StreamSubscription<List<int>> sub;
    final timer = Timer(duration, () {
      unawaited(sub.cancel());
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    sub = response.listen(
      (chunk) {
        if (cancelToken.isCancelled) {
          unawaited(sub.cancel());
          if (!completer.isCompleted) {
            completer.complete();
          }
          return;
        }
        totalBytes += chunk.length;
        final elapsedMs = transferWatch.elapsedMilliseconds;
        if (!warmed && elapsedMs >= _warmupMs) {
          warmed = true;
          warmupBytes = totalBytes;
          warmupMicros = transferWatch.elapsedMicroseconds;
        }
        if (elapsedMs - lastEmitMs >= _progressIntervalMs && elapsedMs > 0) {
          lastEmitMs = elapsedMs;
          final currentBps = _computeSpeed(
            totalBytes: totalBytes,
            elapsedMicros: transferWatch.elapsedMicroseconds,
            warmupBytes: warmupBytes,
            warmupMicros: warmupMicros,
            warmed: warmed,
          );
          if (currentBps != null) {
            onSample(currentBps);
          }
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      onError: (Object err) {
        streamError = err.toString();
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      cancelOnError: true,
    );
    try {
      await completer.future;
    } finally {
      timer.cancel();
    }
    if (cancelToken.isCancelled) {
      throw const SpeedTestCancelledException();
    }
    if (streamError != null && totalBytes < _minPartialDownloadBytes) {
      return (bytesPerSec: null, error: streamError);
    }
    final speed = _computeSpeed(
      totalBytes: totalBytes,
      elapsedMicros: transferWatch.elapsedMicroseconds,
      warmupBytes: warmupBytes,
      warmupMicros: warmupMicros,
      warmed: warmed,
    );
    return (
      bytesPerSec: speed,
      error: speed == null ? (streamError ?? 'no data') : null,
    );
  }

  Future<({double? bytesPerSec, String? error})> _measureUpload({
    required HttpClient client,
    required String url,
    required Duration duration,
    required int maxBytes,
    required SpeedTestCancelToken cancelToken,
    required ValueChanged<double> onSample,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      return (bytesPerSec: null, error: 'invalid upload url');
    }
    try {
      final probeSize = maxBytes < _probeUploadBytes
          ? maxBytes
          : _probeUploadBytes;
      final probe = await _postUploadBytes(
        client: client,
        uri: uri,
        totalBytes: probeSize,
        timeout: Duration(seconds: (duration.inSeconds + 4).clamp(8, 15)),
        cancelToken: cancelToken,
        onSample: onSample,
      );
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      if (probe.bytesPerSec == null) {
        return (bytesPerSec: null, error: probe.error);
      }
      onSample(probe.bytesPerSec!);
      final targetSeconds = (duration.inSeconds - 1).clamp(2, 6);
      if (probe.elapsedMs > 1800 || maxBytes <= probeSize) {
        return (bytesPerSec: probe.bytesPerSec, error: null);
      }
      final planned = (probe.bytesPerSec! * targetSeconds)
          .round()
          .clamp(_minMainUploadBytes, maxBytes);
      final mainRun = await _postUploadBytes(
        client: client,
        uri: uri,
        totalBytes: planned,
        timeout: duration + const Duration(seconds: 6),
        cancelToken: cancelToken,
        onSample: onSample,
      );
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      return (
        bytesPerSec: mainRun.bytesPerSec ?? probe.bytesPerSec,
        error: mainRun.bytesPerSec == null ? mainRun.error : null,
      );
    } on SpeedTestCancelledException {
      rethrow;
    } catch (error) {
      if (cancelToken.isCancelled) {
        throw const SpeedTestCancelledException();
      }
      return (bytesPerSec: null, error: error.toString());
    }
  }

  Future<({double? bytesPerSec, int elapsedMs, String? error})>
  _postUploadBytes({
    required HttpClient client,
    required Uri uri,
    required int totalBytes,
    required Duration timeout,
    required SpeedTestCancelToken cancelToken,
    required ValueChanged<double> onSample,
  }) async {
    final watch = Stopwatch()..start();
    final request = await client.postUrl(uri).timeout(timeout);
    request.contentLength = totalBytes;
    request.bufferOutput = false;
    _applyRequestHeaders(request, uri);
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/octet-stream',
    );
    var remaining = totalBytes;
    var sent = 0;
    var lastEmitMs = 0;
    while (remaining > 0) {
      if (cancelToken.isCancelled) {
        request.abort();
        throw const SpeedTestCancelledException();
      }
      final chunkLen = remaining >= _uploadChunk.length
          ? _uploadChunk.length
          : remaining;
      if (chunkLen == _uploadChunk.length) {
        request.add(_uploadChunk);
      } else {
        request.add(_uploadChunk.sublist(0, chunkLen));
      }
      remaining -= chunkLen;
      sent += chunkLen;
      if (sent % (256 * 1024) == 0 || remaining == 0) {
        await request.flush().timeout(timeout);
        final elapsedMs = watch.elapsedMilliseconds;
        if (elapsedMs - lastEmitMs >= _progressIntervalMs && elapsedMs > 0) {
          lastEmitMs = elapsedMs;
          onSample(sent * 1000.0 / elapsedMs);
        }
      }
    }
    final response = await request.close().timeout(timeout);
    await response.drain<void>().timeout(timeout);
    watch.stop();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return (
        bytesPerSec: null,
        elapsedMs: watch.elapsedMilliseconds,
        error: 'HTTP ${response.statusCode}',
      );
    }
    final micros = watch.elapsedMicroseconds;
    if (micros <= 0 || totalBytes <= 0) {
      return (
        bytesPerSec: null,
        elapsedMs: watch.elapsedMilliseconds,
        error: 'no data',
      );
    }
    return (
      bytesPerSec: totalBytes * 1000000.0 / micros,
      elapsedMs: watch.elapsedMilliseconds,
      error: null,
    );
  }

  double? _computeSpeed({
    required int totalBytes,
    required int elapsedMicros,
    required int warmupBytes,
    required int warmupMicros,
    required bool warmed,
  }) {
    if (totalBytes <= 0 || elapsedMicros <= 0) {
      return null;
    }
    final steadyMicros = elapsedMicros - warmupMicros;
    final steadyBytes = totalBytes - warmupBytes;
    if (warmed && steadyMicros >= 600000 && steadyBytes > 0) {
      return steadyBytes * 1000000.0 / steadyMicros;
    }
    return totalBytes * 1000000.0 / elapsedMicros;
  }
}
