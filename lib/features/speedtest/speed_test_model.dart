import 'package:flutter/foundation.dart';

enum SpeedTestPhase { queued, downloading, uploading }

@immutable
class SpeedTestConfig {
  static const legacyCloudflareDownloadUrl =
      'https://speed.cloudflare.com/__down?bytes=25000000';
  static const legacyCloudflareUploadUrl = 'https://speed.cloudflare.com/__up';
  static const defaultDownloadUrl =
      'https://mensura.cdn-apple.com/api/v1/gm/large';
  static const defaultUploadUrl =
      'https://mensura.cdn-apple.com/api/v1/gm/slurp';
  static const fallbackDownloadUrls = <String>[
    defaultDownloadUrl,
    'https://dl.google.com/chrome/install/ChromeStandaloneSetup64.exe',
    'https://speed.cloudflare.com/__down?bytes=50000000',
  ];
  static const fallbackUploadUrls = <String>[
    defaultUploadUrl,
    legacyCloudflareUploadUrl,
  ];
  static const defaultDurationSeconds = 5;
  static const defaultMaxUploadMb = 8;
  static const durationOptions = [3, 5, 8, 10];
  static const maxUploadMbOptions = [2, 4, 8, 16];

  final String downloadUrl;
  final String uploadUrl;
  final int durationSeconds;
  final int maxUploadMb;
  final bool showMbps;

  const SpeedTestConfig({
    this.downloadUrl = defaultDownloadUrl,
    this.uploadUrl = defaultUploadUrl,
    this.durationSeconds = defaultDurationSeconds,
    this.maxUploadMb = defaultMaxUploadMb,
    this.showMbps = false,
  });

  SpeedTestConfig copyWith({
    String? downloadUrl,
    String? uploadUrl,
    int? durationSeconds,
    int? maxUploadMb,
    bool? showMbps,
  }) {
    return SpeedTestConfig(
      downloadUrl: downloadUrl ?? this.downloadUrl,
      uploadUrl: uploadUrl ?? this.uploadUrl,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      maxUploadMb: maxUploadMb ?? this.maxUploadMb,
      showMbps: showMbps ?? this.showMbps,
    );
  }

  Map<String, Object?> toJson() => {
    'downloadUrl': downloadUrl,
    'uploadUrl': uploadUrl,
    'durationSeconds': durationSeconds,
    'maxUploadMb': maxUploadMb,
    'showMbps': showMbps,
  };

  factory SpeedTestConfig.fromJson(Map<String, Object?> json) {
    final download = json['downloadUrl'];
    final upload = json['uploadUrl'];
    final duration = json['durationSeconds'];
    final maxUpload = json['maxUploadMb'];
    final mbps = json['showMbps'];
    final parsedDownload = download is String && download.trim().isNotEmpty
        ? download.trim()
        : defaultDownloadUrl;
    final parsedUpload = upload is String && upload.trim().isNotEmpty
        ? upload.trim()
        : defaultUploadUrl;
    return SpeedTestConfig(
      downloadUrl: parsedDownload == legacyCloudflareDownloadUrl
          ? defaultDownloadUrl
          : parsedDownload,
      uploadUrl: parsedUpload == legacyCloudflareUploadUrl
          ? defaultUploadUrl
          : parsedUpload,
      durationSeconds: duration is int && duration >= 2 && duration <= 30
          ? duration
          : defaultDurationSeconds,
      maxUploadMb: maxUpload is int && maxUpload >= 1 && maxUpload <= 64
          ? maxUpload
          : defaultMaxUploadMb,
      showMbps: mbps is bool ? mbps : false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SpeedTestConfig &&
      other.downloadUrl == downloadUrl &&
      other.uploadUrl == uploadUrl &&
      other.durationSeconds == durationSeconds &&
      other.maxUploadMb == maxUploadMb &&
      other.showMbps == showMbps;

  @override
  int get hashCode => Object.hash(
    downloadUrl,
    uploadUrl,
    durationSeconds,
    maxUploadMb,
    showMbps,
  );
}

@immutable
class SpeedTestProgress {
  final SpeedTestPhase phase;
  final double? downloadBytesPerSec;
  final double? uploadBytesPerSec;

  const SpeedTestProgress({
    required this.phase,
    this.downloadBytesPerSec,
    this.uploadBytesPerSec,
  });

  @override
  bool operator ==(Object other) =>
      other is SpeedTestProgress &&
      other.phase == phase &&
      other.downloadBytesPerSec == downloadBytesPerSec &&
      other.uploadBytesPerSec == uploadBytesPerSec;

  @override
  int get hashCode => Object.hash(phase, downloadBytesPerSec, uploadBytesPerSec);
}

@immutable
class ProxySpeedResult {
  final String proxyName;
  final double? downloadBytesPerSec;
  final double? uploadBytesPerSec;
  final int? latencyMs;
  final DateTime testedAt;
  final String? error;
  final String? downloadError;
  final String? uploadError;

  const ProxySpeedResult({
    required this.proxyName,
    this.downloadBytesPerSec,
    this.uploadBytesPerSec,
    this.latencyMs,
    required this.testedAt,
    this.error,
    this.downloadError,
    this.uploadError,
  });

  bool get hasSpeed => downloadBytesPerSec != null || uploadBytesPerSec != null;

  @override
  bool operator ==(Object other) =>
      other is ProxySpeedResult &&
      other.proxyName == proxyName &&
      other.downloadBytesPerSec == downloadBytesPerSec &&
      other.uploadBytesPerSec == uploadBytesPerSec &&
      other.latencyMs == latencyMs &&
      other.testedAt == testedAt &&
      other.error == error &&
      other.downloadError == downloadError &&
      other.uploadError == uploadError;

  @override
  int get hashCode => Object.hash(
    proxyName,
    downloadBytesPerSec,
    uploadBytesPerSec,
    latencyMs,
    testedAt,
    error,
    downloadError,
    uploadError,
  );
}

@immutable
class SpeedTestState {
  final Map<String, ProxySpeedResult> results;
  final Map<String, SpeedTestProgress> active;
  final Set<String> testingGroups;
  final SpeedTestConfig config;

  const SpeedTestState({
    this.results = const {},
    this.active = const {},
    this.testingGroups = const {},
    this.config = const SpeedTestConfig(),
  });

  bool get isRunning => active.isNotEmpty;

  SpeedTestState copyWith({
    Map<String, ProxySpeedResult>? results,
    Map<String, SpeedTestProgress>? active,
    Set<String>? testingGroups,
    SpeedTestConfig? config,
  }) {
    return SpeedTestState(
      results: results ?? this.results,
      active: active ?? this.active,
      testingGroups: testingGroups ?? this.testingGroups,
      config: config ?? this.config,
    );
  }
}

String formatSpeedValue(
  double? bytesPerSec, {
  required bool showMbps,
  bool compact = false,
}) {
  if (bytesPerSec == null || bytesPerSec.isNaN || bytesPerSec < 0) {
    return '--';
  }
  if (showMbps) {
    final mbps = bytesPerSec * 8 / 1000000;
    if (mbps >= 100) {
      return '${mbps.toStringAsFixed(0)}${compact ? 'Mbps' : ' Mbps'}';
    }
    if (mbps >= 1) {
      return '${mbps.toStringAsFixed(1)}${compact ? 'Mbps' : ' Mbps'}';
    }
    final kbps = bytesPerSec * 8 / 1000;
    return '${kbps.toStringAsFixed(0)}${compact ? 'Kbps' : ' Kbps'}';
  }
  const mb = 1024 * 1024;
  const kb = 1024;
  if (bytesPerSec >= mb) {
    final value = bytesPerSec / mb;
    final digits = value >= 100 ? 0 : 1;
    return '${value.toStringAsFixed(digits)}${compact ? 'M/s' : ' MB/s'}';
  }
  if (bytesPerSec >= kb) {
    final value = bytesPerSec / kb;
    return '${value.toStringAsFixed(0)}${compact ? 'K/s' : ' KB/s'}';
  }
  return '${bytesPerSec.toStringAsFixed(0)}${compact ? 'B/s' : ' B/s'}';
}
