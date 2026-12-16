import 'dart:async';

import 'package:fl_clash/common/preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'desktop_app_bypass.dart';

final initialDesktopAppBypassProvider = Provider<DesktopAppBypassConfig>(
  (_) => const DesktopAppBypassConfig(),
);

final desktopAppBypassProvider =
    NotifierProvider<DesktopAppBypassNotifier, DesktopAppBypassConfig>(
      DesktopAppBypassNotifier.new,
    );

class DesktopAppBypassNotifier extends Notifier<DesktopAppBypassConfig> {
  @override
  DesktopAppBypassConfig build() {
    return ref.read(initialDesktopAppBypassProvider);
  }

  void _commit(DesktopAppBypassConfig next) {
    if (next == state) {
      return;
    }
    state = next;
    unawaited(preferences.saveDesktopAppBypassMap(next.toJson()));
  }

  void setEnabled(bool enable) {
    _commit(state.copyWith(enable: enable));
  }

  void toggleApp({
    required String processName,
    String processPath = '',
    String label = '',
    DesktopAppMatchType matchType = DesktopAppMatchType.processName,
    DesktopAppRuleAction action = DesktopAppRuleAction.direct,
  }) {
    final trimmed = processName.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final key = trimmed.toLowerCase();
    final existing = state.rules.indexWhere((item) => item.normalizedKey == key);
    if (existing != -1) {
      final nextRules = List<DesktopAppRule>.of(state.rules)..removeAt(existing);
      _commit(state.copyWith(rules: nextRules));
      return;
    }
    final nextRules = [
      DesktopAppRule(
        processName: trimmed,
        processPath: processPath.trim(),
        label: label.trim(),
        matchType: matchType,
        action: action,
      ),
      ...state.rules,
    ];
    _commit(state.copyWith(rules: nextRules));
  }

  void upsertRule(DesktopAppRule rule) {
    final key = rule.normalizedKey;
    if (key.isEmpty) {
      return;
    }
    final nextRules = List<DesktopAppRule>.of(state.rules);
    final index = nextRules.indexWhere((item) => item.normalizedKey == key);
    if (index == -1) {
      nextRules.insert(0, rule);
    } else {
      nextRules[index] = rule;
    }
    _commit(state.copyWith(rules: nextRules));
  }

  void removeRule(String processName) {
    final key = processName.trim().toLowerCase();
    final nextRules = state.rules
        .where((item) => item.normalizedKey != key)
        .toList();
    _commit(state.copyWith(rules: nextRules));
  }

  void setMatchType(String processName, DesktopAppMatchType matchType) {
    final key = processName.trim().toLowerCase();
    final nextRules = [
      for (final item in state.rules)
        if (item.normalizedKey == key)
          item.copyWith(matchType: matchType)
        else
          item,
    ];
    _commit(state.copyWith(rules: nextRules));
  }

  void setAction(String processName, DesktopAppRuleAction action) {
    final key = processName.trim().toLowerCase();
    final nextRules = [
      for (final item in state.rules)
        if (item.normalizedKey == key) item.copyWith(action: action) else item,
    ];
    _commit(state.copyWith(rules: nextRules));
  }

  void applyPresets(
    Iterable<DesktopAppRule> presets, {
    bool ensureEnabled = true,
  }) {
    final existing = {for (final rule in state.rules) rule.normalizedKey};
    final additions = <DesktopAppRule>[];
    for (final preset in presets) {
      if (preset.normalizedKey.isNotEmpty &&
          existing.add(preset.normalizedKey)) {
        additions.add(preset);
      }
    }
    if (additions.isEmpty && (!ensureEnabled || state.enable)) {
      return;
    }
    _commit(
      state.copyWith(
        enable: ensureEnabled ? true : state.enable,
        rules: [...state.rules, ...additions],
      ),
    );
  }

  void clearAll() {
    _commit(state.copyWith(rules: const []));
  }
}
