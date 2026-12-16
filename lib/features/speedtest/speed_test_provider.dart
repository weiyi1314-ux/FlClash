import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';

import 'speed_test_model.dart';
import 'speed_tester.dart';

final initialSpeedTestConfigProvider = Provider<SpeedTestConfig>(
  (_) => const SpeedTestConfig(),
);

final speedTestProvider = NotifierProvider<SpeedTestNotifier, SpeedTestState>(
  SpeedTestNotifier.new,
);

class SpeedTestNotifier extends Notifier<SpeedTestState> {
  final ProxySpeedTester _tester = ProxySpeedTester();
  SpeedTestCancelToken? _cancelToken;
  Future<void> _queue = Future<void>.value();

  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  SpeedTestState build() {
    ref.onDispose(cancelAll);
    ref.listen(coreStatusProvider, (_, next) {
      if (next != CoreStatus.connected) {
        cancelAll();
      }
    });
    return SpeedTestState(config: ref.read(initialSpeedTestConfigProvider));
  }

  Future<void> updateConfig(SpeedTestConfig config) async {
    state = state.copyWith(config: config);
    await preferences.saveSpeedTestConfigMap(config.toJson());
  }

  void clearResults() {
    state = state.copyWith(results: const {});
  }

  void cancelAll() {
    _cancelToken?.cancel();
    _cancelToken = null;
    if (state.active.isNotEmpty || state.testingGroups.isNotEmpty) {
      state = state.copyWith(active: const {}, testingGroups: const {});
    }
  }

  Future<void> testProxy(Proxy proxy, {bool showSummaryBanner = true}) async {
    final resolved = _resolveLeafName(proxy.name);
    if (resolved.isEmpty) {
      return;
    }
    await _enqueue(
      targets: [resolved],
      showSummaryBanner: showSummaryBanner,
    );
  }

  Future<void> testCurrentGroupSelected(String groupName) async {
    final group = ref.read(groupsProvider).getGroup(groupName);
    if (group == null) {
      return;
    }
    final selectedName = ref.read(selectedProxyNameProvider(groupName));
    final targetName = (selectedName != null && selectedName.isNotEmpty)
        ? selectedName
        : group.all.firstOrNull?.name;
    if (targetName == null || targetName.isEmpty) {
      return;
    }
    final resolved = _resolveLeafName(targetName);
    if (resolved.isEmpty) {
      return;
    }
    await _enqueue(targets: [resolved], showSummaryBanner: true);
  }

  Future<void> testGroup(String groupName, {bool matchSearch = true}) async {
    if (state.testingGroups.contains(groupName)) {
      cancelAll();
      return;
    }
    final group = ref.read(groupsProvider).getGroup(groupName);
    if (group == null) {
      return;
    }
    final query = SearchQuery(
      matchSearch ? ref.read(queryProvider(QueryTag.proxies)) : '',
    );
    final proxies = group.all
        .whereMatches(query, (proxy) => proxy.searchFields)
        .toList();
    final seen = <String>{};
    final targets = <String>[];
    for (final proxy in proxies) {
      final resolved = _resolveLeafName(proxy.name);
      if (resolved.isNotEmpty && seen.add(resolved)) {
        targets.add(resolved);
      }
    }
    if (targets.isEmpty) {
      return;
    }
    await _enqueue(
      targets: targets,
      groupName: groupName,
      showSummaryBanner: false,
    );
  }

  String _resolveLeafName(String proxyName) {
    final groups = ref.read(groupsProvider);
    final selectedMap = ref.read(
      currentProfileProvider.select((profile) => profile?.selectedMap ?? {}),
    );
    final resolved = computeRealSelectedProxyState(
      proxyName,
      groups: groups,
      selectedMap: selectedMap,
    );
    return resolved.proxyName;
  }

  Future<void> _enqueue({
    required List<String> targets,
    String? groupName,
    required bool showSummaryBanner,
  }) async {
    if (!_checkReady()) {
      return;
    }
    cancelAll();
    final token = SpeedTestCancelToken();
    _cancelToken = token;
    final nextActive = <String, SpeedTestProgress>{
      for (final name in targets)
        name: const SpeedTestProgress(phase: SpeedTestPhase.queued),
    };
    state = state.copyWith(
      active: nextActive,
      testingGroups: {if (groupName != null) groupName},
    );
    final run = _queue.then(
      (_) => _runSession(
        targets: targets,
        token: token,
        groupName: groupName,
        showSummaryBanner: showSummaryBanner,
      ),
    );
    _queue = run.catchError((Object _) {});
    await run;
  }

  bool _checkReady() {
    final isZh = currentAppLocalizations.localeName.startsWith('zh');
    if (ref.read(safeModeProvider)) {
      dialogs.showBanner(
        isZh ? '安全模式下未开启本地代理端口，无法测速' : 'Speed test unavailable in safe mode',
        level: BannerLevel.warning,
      );
      return false;
    }
    if (ref.read(coreStatusProvider) != CoreStatus.connected ||
        !ref.read(isStartProvider)) {
      dialogs.showBanner(
        isZh
            ? '请先启动代理后再进行节点测速'
            : 'Start the proxy before running a speed test',
        level: BannerLevel.warning,
      );
      return false;
    }
    if (_resolveLocalProxyPort() <= 0) {
      dialogs.showBanner(
        isZh
            ? '未启用本地混合或 HTTP 代理端口，无法测速'
            : 'Enable mixed or HTTP proxy port before speed testing',
        level: BannerLevel.warning,
      );
      return false;
    }
    return true;
  }

  int _resolveLocalProxyPort() {
    final clash = ref.read(patchClashConfigProvider);
    if (clash.mixedPort > 0) {
      return clash.mixedPort;
    }
    return clash.port;
  }

  Future<void> _runSession({
    required List<String> targets,
    required SpeedTestCancelToken token,
    required String? groupName,
    required bool showSummaryBanner,
  }) async {
    final originalMode = ref.read(patchClashConfigProvider).mode;
    final originalGlobal = ref
        .read(groupsProvider)
        .getGroup(GroupName.GLOBAL.name)
        ?.realNow;
    final localPort = _resolveLocalProxyPort();
    final hostCredential = ref.read(hostCredentialProvider);
    final checkCertificate = ref.read(appSettingProvider).checkCertificate;
    final config = state.config;
    var modePatched = false;
    try {
      if (originalMode != Mode.global) {
        await _core.api.patchConfig(const ConfigPatch(mode: 'global'));
        modePatched = true;
      }
      for (final proxyName in targets) {
        if (token.isCancelled || !ref.mounted) {
          break;
        }
        try {
          await _core.api.selectProxy(GroupName.GLOBAL.name, proxyName);
        } catch (error) {
          _recordResult(
            token,
            ProxySpeedResult(
              proxyName: proxyName,
              testedAt: DateTime.now(),
              error: error.toString(),
            ),
          );
          continue;
        }
        try {
          final result = await _tester.measure(
            proxyName: proxyName,
            mixedPort: localPort,
            hostCredential: hostCredential,
            config: config,
            checkCertificate: checkCertificate,
            cancelToken: token,
            onProgress: (progress) {
              if (!token.isCancelled && ref.mounted) {
                state = state.copyWith(
                  active: {...state.active, proxyName: progress},
                );
              }
            },
          );
          _recordResult(token, result);
          if (showSummaryBanner && !token.isCancelled) {
            _notifySingleResult(result, config.showMbps);
          }
        } on SpeedTestCancelledException {
          break;
        }
      }
    } catch (error) {
      commonPrint.log(
        'Speed test session failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    } finally {
      await _restoreRoute(
        originalGlobal: originalGlobal,
        modePatched: modePatched,
      );
      if (ref.mounted && identical(_cancelToken, token)) {
        _cancelToken = null;
        state = state.copyWith(
          active: const {},
          testingGroups: groupName == null
              ? const {}
              : ({...state.testingGroups}..remove(groupName)),
        );
      }
    }
  }

  Future<void> _restoreRoute({
    required String? originalGlobal,
    required bool modePatched,
  }) async {
    if (!ref.mounted || ref.read(coreStatusProvider) != CoreStatus.connected) {
      return;
    }
    final savedGlobal = ref.read(selectedMapProvider)[GroupName.GLOBAL.name];
    final restoreGlobal = savedGlobal != null && savedGlobal.isNotEmpty
        ? savedGlobal
        : originalGlobal;
    try {
      if (restoreGlobal != null && restoreGlobal.isNotEmpty) {
        await _core.api.selectProxy(GroupName.GLOBAL.name, restoreGlobal);
      }
    } catch (error) {
      commonPrint.log(
        'restore GLOBAL selection failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
    if (modePatched) {
      final targetMode = ref.read(patchClashConfigProvider).mode;
      try {
        await _core.api.patchConfig(ConfigPatch(mode: targetMode.name));
      } catch (error) {
        commonPrint.log(
          'restore mode failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
    }
  }

  void _recordResult(SpeedTestCancelToken token, ProxySpeedResult result) {
    if (token.isCancelled || !ref.mounted) {
      return;
    }
    final nextActive = Map<String, SpeedTestProgress>.of(state.active)
      ..remove(result.proxyName);
    state = state.copyWith(
      results: {...state.results, result.proxyName: result},
      active: nextActive,
    );
  }

  void _notifySingleResult(ProxySpeedResult result, bool showMbps) {
    final isZh = currentAppLocalizations.localeName.startsWith('zh');
    if (!result.hasSpeed) {
      dialogs.showBanner(
        isZh
            ? '${result.proxyName} 测速失败'
            : 'Speed test failed for ${result.proxyName}',
        level: BannerLevel.error,
      );
      return;
    }
    final down = formatSpeedValue(
      result.downloadBytesPerSec,
      showMbps: showMbps,
    );
    final up = formatSpeedValue(result.uploadBytesPerSec, showMbps: showMbps);
    dialogs.showBanner(
      isZh
          ? '${result.proxyName}：↓ $down  ↑ $up'
          : '${result.proxyName}: ↓ $down  ↑ $up',
    );
  }
}
