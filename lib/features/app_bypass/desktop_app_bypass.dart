import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

enum DesktopAppMatchType {
  processName,
  processPath;

  static DesktopAppMatchType parse(Object? raw) => values.firstWhere(
    (item) => item.name == raw,
    orElse: () => DesktopAppMatchType.processName,
  );
}

enum DesktopAppRuleAction {
  direct,
  reject;

  String get clashTarget => switch (this) {
    DesktopAppRuleAction.direct => RuleTarget.DIRECT.value,
    DesktopAppRuleAction.reject => RuleTarget.REJECT.value,
  };

  static DesktopAppRuleAction parse(Object? raw) => values.firstWhere(
    (item) => item.name == raw,
    orElse: () => DesktopAppRuleAction.direct,
  );
}

@immutable
class DesktopAppPreset {
  final String processName;
  final String zhLabel;
  final String enLabel;

  const DesktopAppPreset({
    required this.processName,
    required this.zhLabel,
    required this.enLabel,
  });

  String labelFor({required bool zh}) => zh ? zhLabel : enLabel;
}

const chinaCommonDesktopApps = <DesktopAppPreset>[
  DesktopAppPreset(processName: 'WeChat.exe', zhLabel: '微信', enLabel: 'WeChat'),
  DesktopAppPreset(
    processName: 'Weixin.exe',
    zhLabel: '微信 (4.x)',
    enLabel: 'Weixin (4.x)',
  ),
  DesktopAppPreset(processName: 'QQ.exe', zhLabel: 'QQ', enLabel: 'QQ'),
  DesktopAppPreset(processName: 'TIM.exe', zhLabel: 'TIM', enLabel: 'TIM'),
  DesktopAppPreset(
    processName: 'WXWork.exe',
    zhLabel: '企业微信',
    enLabel: 'WeCom',
  ),
  DesktopAppPreset(
    processName: 'DingTalk.exe',
    zhLabel: '钉钉',
    enLabel: 'DingTalk',
  ),
  DesktopAppPreset(
    processName: 'Feishu.exe',
    zhLabel: '飞书',
    enLabel: 'Feishu',
  ),
  DesktopAppPreset(
    processName: 'WeMeetApp.exe',
    zhLabel: '腾讯会议',
    enLabel: 'Tencent Meeting',
  ),
  DesktopAppPreset(
    processName: 'cloudmusic.exe',
    zhLabel: '网易云音乐',
    enLabel: 'NetEase Cloud Music',
  ),
  DesktopAppPreset(
    processName: 'QQMusic.exe',
    zhLabel: 'QQ音乐',
    enLabel: 'QQ Music',
  ),
  DesktopAppPreset(
    processName: 'KuGou.exe',
    zhLabel: '酷狗音乐',
    enLabel: 'KuGou Music',
  ),
  DesktopAppPreset(
    processName: 'BaiduNetdisk.exe',
    zhLabel: '百度网盘',
    enLabel: 'Baidu Netdisk',
  ),
  DesktopAppPreset(
    processName: 'QuarkCloudDrive.exe',
    zhLabel: '夸克网盘',
    enLabel: 'Quark Cloud Drive',
  ),
  DesktopAppPreset(
    processName: 'aDrive.exe',
    zhLabel: '阿里云盘',
    enLabel: 'Alibaba Cloud Drive',
  ),
  DesktopAppPreset(
    processName: 'Thunder.exe',
    zhLabel: '迅雷',
    enLabel: 'Thunder',
  ),
  DesktopAppPreset(
    processName: 'bilibili.exe',
    zhLabel: '哔哩哔哩',
    enLabel: 'Bilibili',
  ),
  DesktopAppPreset(
    processName: 'douyin.exe',
    zhLabel: '抖音',
    enLabel: 'Douyin',
  ),
  DesktopAppPreset(
    processName: 'QyClient.exe',
    zhLabel: '爱奇艺',
    enLabel: 'iQIYI',
  ),
  DesktopAppPreset(
    processName: 'QQLive.exe',
    zhLabel: '腾讯视频',
    enLabel: 'Tencent Video',
  ),
  DesktopAppPreset(
    processName: 'wps.exe',
    zhLabel: 'WPS Office',
    enLabel: 'WPS Office',
  ),
  DesktopAppPreset(
    processName: 'JianyingPro.exe',
    zhLabel: '剪映专业版',
    enLabel: 'CapCut / Jianying',
  ),
  DesktopAppPreset(
    processName: 'AliWorkbench.exe',
    zhLabel: '千牛工作台',
    enLabel: 'AliWorkbench',
  ),
  DesktopAppPreset(
    processName: 'Doubao.exe',
    zhLabel: '豆包',
    enLabel: 'Doubao',
  ),
  DesktopAppPreset(
    processName: 'wegame.exe',
    zhLabel: 'WeGame',
    enLabel: 'WeGame',
  ),
  DesktopAppPreset(
    processName: 'steam.exe',
    zhLabel: 'Steam',
    enLabel: 'Steam',
  ),
  DesktopAppPreset(
    processName: 'ToDesk.exe',
    zhLabel: 'ToDesk 远程控制',
    enLabel: 'ToDesk',
  ),
  DesktopAppPreset(
    processName: 'SunloginClient.exe',
    zhLabel: '向日葵远程控制',
    enLabel: 'Sunlogin',
  ),
];

@immutable
class DesktopAppRule {
  final String processName;
  final String processPath;
  final String label;
  final DesktopAppMatchType matchType;
  final DesktopAppRuleAction action;
  final bool enabled;

  const DesktopAppRule({
    required this.processName,
    this.processPath = '',
    this.label = '',
    this.matchType = DesktopAppMatchType.processName,
    this.action = DesktopAppRuleAction.direct,
    this.enabled = true,
  });

  String get normalizedKey => processName.trim().toLowerCase();

  String get displayLabel => label.trim().isNotEmpty ? label.trim() : processName;

  Rule? toClashRule({int id = -1}) {
    if (!enabled) {
      return null;
    }
    final trimmedPath = processPath.trim();
    final trimmedName = processName.trim();
    if (matchType == DesktopAppMatchType.processPath && trimmedPath.isNotEmpty) {
      return Rule(
        id: id,
        ruleAction: RuleAction.PROCESS_PATH,
        content: trimmedPath,
        ruleTarget: action.clashTarget,
      );
    }
    if (trimmedName.isEmpty) {
      return null;
    }
    return Rule(
      id: id,
      ruleAction: RuleAction.PROCESS_NAME,
      content: trimmedName,
      ruleTarget: action.clashTarget,
    );
  }

  DesktopAppRule copyWith({
    String? processName,
    String? processPath,
    String? label,
    DesktopAppMatchType? matchType,
    DesktopAppRuleAction? action,
    bool? enabled,
  }) {
    return DesktopAppRule(
      processName: processName ?? this.processName,
      processPath: processPath ?? this.processPath,
      label: label ?? this.label,
      matchType: matchType ?? this.matchType,
      action: action ?? this.action,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, Object?> toJson() => {
    'processName': processName,
    'processPath': processPath,
    'label': label,
    'matchType': matchType.name,
    'action': action.name,
    'enabled': enabled,
  };

  factory DesktopAppRule.fromJson(Map<String, Object?> json) {
    final name = (json['processName'] as String? ?? '').trim();
    final path = (json['processPath'] as String? ?? '').trim();
    final label = (json['label'] as String? ?? '').trim();
    final enabled = json['enabled'];
    return DesktopAppRule(
      processName: name,
      processPath: path,
      label: label,
      matchType: DesktopAppMatchType.parse(json['matchType']),
      action: DesktopAppRuleAction.parse(json['action']),
      enabled: enabled is bool ? enabled : true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DesktopAppRule &&
      other.processName == processName &&
      other.processPath == processPath &&
      other.label == label &&
      other.matchType == matchType &&
      other.action == action &&
      other.enabled == enabled;

  @override
  int get hashCode =>
      Object.hash(processName, processPath, label, matchType, action, enabled);
}

@immutable
class DesktopAppBypassConfig {
  final bool enable;
  final List<DesktopAppRule> rules;

  const DesktopAppBypassConfig({
    this.enable = true,
    this.rules = const [],
  });

  List<Rule> get activeClashRules {
    if (!enable || rules.isEmpty) {
      return const [];
    }
    final seen = <String>{};
    final out = <Rule>[];
    var syntheticId = -10000;
    for (final item in rules) {
      final rule = item.toClashRule(id: syntheticId--);
      if (rule == null) {
        continue;
      }
      if (seen.add(rule.rawValue.toLowerCase())) {
        out.add(rule);
      }
    }
    return out;
  }

  DesktopAppRule? findByProcess(String processName) {
    final target = processName.trim().toLowerCase();
    if (target.isEmpty) {
      return null;
    }
    for (final rule in rules) {
      if (rule.normalizedKey == target) {
        return rule;
      }
    }
    return null;
  }

  bool containsProcess(String processName) => findByProcess(processName) != null;

  bool isBypassed(String processName) {
    if (!enable) {
      return false;
    }
    final rule = findByProcess(processName);
    return rule != null &&
        rule.enabled &&
        rule.action == DesktopAppRuleAction.direct;
  }

  DesktopAppBypassConfig copyWith({
    bool? enable,
    List<DesktopAppRule>? rules,
  }) {
    return DesktopAppBypassConfig(
      enable: enable ?? this.enable,
      rules: rules ?? this.rules,
    );
  }

  Map<String, Object?> toJson() => {
    'enable': enable,
    'rules': [for (final rule in rules) rule.toJson()],
  };

  factory DesktopAppBypassConfig.fromJson(Map<String, Object?> json) {
    final enable = json['enable'];
    final rawRules = json['rules'];
    final rules = <DesktopAppRule>[];
    final seen = <String>{};
    if (rawRules is List) {
      for (final entry in rawRules) {
        if (entry is! Map) {
          continue;
        }
        final rule = DesktopAppRule.fromJson(
          entry is Map<String, Object?>
              ? entry
              : Map<String, Object?>.from(entry),
        );
        if (rule.normalizedKey.isNotEmpty && seen.add(rule.normalizedKey)) {
          rules.add(rule);
        }
      }
    }
    return DesktopAppBypassConfig(
      enable: enable is bool ? enable : true,
      rules: rules,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DesktopAppBypassConfig &&
      other.enable == enable &&
      listEquals(other.rules, rules);

  @override
  int get hashCode => Object.hash(enable, Object.hashAll(rules));
}

List<Rule> prependDesktopBypassRules(
  List<Rule> existing,
  List<Rule> bypassRules,
) {
  if (bypassRules.isEmpty) {
    return existing;
  }
  final existingRaw = {
    for (final rule in existing) rule.rawValue.toLowerCase(),
  };
  final prefix = <Rule>[
    for (final rule in bypassRules)
      if (!existingRaw.contains(rule.rawValue.toLowerCase())) rule,
  ];
  if (prefix.isEmpty) {
    return existing;
  }
  return [...prefix, ...existing];
}
