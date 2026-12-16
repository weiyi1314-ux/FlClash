import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'desktop_app_bypass.dart';
import 'desktop_app_scanner.dart';

class AppBypassStrings {
  final bool zh;

  const AppBypassStrings(this.zh);

  factory AppBypassStrings.of(BuildContext context) {
    final code = Localizations.localeOf(context).languageCode;
    return AppBypassStrings(code == 'zh');
  }

  String get title => zh ? '分应用出站规则' : 'Per-App Outbound Rules';
  String get subtitle => zh
      ? '设置电脑上哪些软件不走代理（直连）或拦截'
      : 'Bypass proxy (DIRECT) or block specific desktop apps';
  String get enableRule => zh ? '启用分应用规则' : 'Enable per-app rules';
  String get disableRule => zh ? '暂停分应用规则' : 'Disable per-app rules';
  String get refreshApps => zh ? '重新扫描本机软件' : 'Rescan desktop apps';
  String get pickExe => zh ? '选择程序 (.exe)' : 'Pick executable';
  String get addManual => zh ? '手动输入进程名' : 'Add process name';
  String get addManualHint =>
      zh ? '例如 WeChat.exe 或完整路径' : 'e.g. WeChat.exe or full path';
  String get applyChinaPreset => zh ? '一键勾选常见国内软件' : 'Select common China apps';
  String get showSystemApps => zh ? '显示系统进程' : 'Show system processes';
  String get clearAll => zh ? '清空全部规则' : 'Clear all rules';
  String get clearAllConfirm => zh
      ? '确定清空所有已配置的分应用出站规则吗？'
      : 'Clear all configured per-app outbound rules?';
  String get noApps => zh ? '未检测到应用，可手动添加或选择 .exe' : 'No apps found';
  String get runningTag => zh ? '运行中' : 'Running';
  String get directTag => zh ? '直连' : 'DIRECT';
  String get rejectTag => zh ? '拦截' : 'REJECT';
  String get matchByName => zh ? '按进程名匹配' : 'Match by process name';
  String get matchByPath => zh ? '按完整路径匹配' : 'Match by full path';
  String get actionDirect => zh ? '直连（不走代理）' : 'Direct (bypass proxy)';
  String get actionReject => zh ? '拦截（禁止联网）' : 'Reject (block traffic)';
  String get removeRule => zh ? '取消勾选' : 'Remove rule';
  String get modeWarning => zh
      ? '当前并非「规则模式」，分应用直连规则仅在规则模式下生效。'
      : 'Per-app rules only apply in Rule mode.';
  String get switchToRule => zh ? '切换规则模式' : 'Switch to Rule';
  String get tunHint => zh
      ? '部分国内软件会无视系统代理；若仍有联网异常，建议开启 TUN 模式。'
      : 'Some apps ignore system proxy; enable TUN if needed.';
  String get enableTun => zh ? '开启 TUN' : 'Enable TUN';
  String get statusDisabled =>
      zh ? '分应用出站规则已暂停，当前所有应用按订阅默认规则分流' : 'Per-app rules are paused';
  String get statusEnabled => zh
      ? '已勾选软件将自动前置写入直连/拦截规则，解决开代理后国内软件无网问题'
      : 'Selected apps prepend DIRECT/REJECT rules ahead of profile rules';
  String selectedCount(int count) => zh ? '已选 $count 项' : '$count selected';
  String presetApplied(int count) =>
      zh ? '已应用常见国内软件直连规则（共 $count 项）' : 'Applied China presets ($count apps)';
  String bypassProcess(String name) =>
      zh ? '让 $name 直连（不走代理）' : 'Bypass proxy for $name (DIRECT)';
  String removeBypassProcess(String name) =>
      zh ? '取消 $name 的直连规则' : 'Remove direct bypass for $name';
  String bypassAdded(String name) =>
      zh ? '已为 $name 添加直连规则并应用' : 'Added DIRECT bypass for $name';
  String bypassRemoved(String name) =>
      zh ? '已移除 $name 的直连规则' : 'Removed DIRECT bypass for $name';
}

@immutable
class DesktopAppRowData {
  final String processName;
  final String processPath;
  final String label;
  final bool running;
  final bool systemApp;
  final DesktopAppRule? rule;

  const DesktopAppRowData({
    required this.processName,
    required this.processPath,
    required this.label,
    required this.running,
    required this.systemApp,
    required this.rule,
  });

  bool get selected => rule != null && rule!.enabled;

  String get normalizedKey => processName.trim().toLowerCase();

  List<String> get searchFields => [label, processName, processPath];
}

List<DesktopAppRowData> mergeDesktopAppRows({
  required DesktopAppBypassConfig config,
  required List<DiscoveredDesktopApp> discovered,
  required bool showSystemApps,
}) {
  final discoveredByKey = <String, DiscoveredDesktopApp>{
    for (final app in discovered) app.normalizedKey: app,
  };
  final rows = <DesktopAppRowData>[];
  final seen = <String>{};

  for (final rule in config.rules) {
    final key = rule.normalizedKey;
    if (key.isEmpty || !seen.add(key)) {
      continue;
    }
    final found = discoveredByKey[key];
    rows.add(
      DesktopAppRowData(
        processName: rule.processName,
        processPath: rule.processPath.isNotEmpty
            ? rule.processPath
            : (found?.processPath ?? ''),
        label: rule.label.isNotEmpty
            ? rule.label
            : (found?.label ?? rule.processName),
        running: found?.running ?? false,
        systemApp: found?.systemApp ?? false,
        rule: rule,
      ),
    );
  }

  for (final app in discovered) {
    final key = app.normalizedKey;
    if (key.isEmpty || !seen.add(key)) {
      continue;
    }
    if (app.systemApp && !showSystemApps) {
      continue;
    }
    rows.add(
      DesktopAppRowData(
        processName: app.processName,
        processPath: app.processPath,
        label: app.label,
        running: app.running,
        systemApp: app.systemApp,
        rule: null,
      ),
    );
  }
  return rows;
}

class DesktopAppBypassBanner extends StatelessWidget {
  final Glyph glyph;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final bool warning;

  const DesktopAppBypassBanner({
    super.key,
    required this.glyph,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final accent = warning ? colorScheme.warning : colorScheme.primary;
    return Padding(
      padding: context.listInsets.page(top: 4, bottom: 4),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: accent.withValues(alpha: 0.12),
          shape: AppShape.lg.copyWith(
            side: BorderSide(color: accent.withValues(alpha: 0.28)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            spacing: 10,
            children: [
              GlyphIcon(glyph, size: 18, color: accent),
              Expanded(
                child: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurface),
                ),
              ),
              TonalButton(
                size: TonalButtonSize.compact,
                label: actionLabel,
                onPressed: onAction,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DesktopAppBypassStatusBar extends StatelessWidget {
  final bool enabled;
  final int activeCount;
  final VoidCallback onEnable;

  const DesktopAppBypassStatusBar({
    super.key,
    required this.enabled,
    required this.activeCount,
    required this.onEnable,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppBypassStrings.of(context);
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16, 6, enabled ? 16 : 8, 6),
      child: Row(
        spacing: 12,
        children: [
          GlyphIcon(
            enabled ? AppGlyphs.split : AppGlyphs.info,
            size: 20,
            color: colorScheme.onSurfaceVariant,
          ),
          Expanded(
            child: Text(
              enabled ? strings.statusEnabled : strings.statusDisabled,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: colorScheme.onSurface),
            ),
          ),
          if (enabled)
            TonalChip(
              label: strings.selectedCount(activeCount),
              color: colorScheme.primary.opacity15,
              foregroundColor: colorScheme.primary,
            )
          else
            TonalButton(
              size: TonalButtonSize.compact,
              label: appLocalizations.turnOn,
              onPressed: onEnable,
            ),
        ],
      ),
    );
  }
}

class DesktopAppBypassRow extends StatelessWidget {
  final DesktopAppRowData item;
  final VoidCallback onToggle;
  final ValueChanged<DesktopAppRuleAction> onActionChange;
  final ValueChanged<DesktopAppMatchType> onMatchTypeChange;
  final VoidCallback onRemove;

  const DesktopAppBypassRow({
    super.key,
    required this.item,
    required this.onToggle,
    required this.onActionChange,
    required this.onMatchTypeChange,
    required this.onRemove,
  });

  List<PopupMenuItem> _menuItems(BuildContext context) {
    final strings = AppBypassStrings.of(context);
    final rule = item.rule;
    if (rule == null) {
      return [
        PopupMenuItem(
          glyph: AppGlyphs.checkCircle,
          label: strings.actionDirect,
          onPressed: onToggle,
        ),
      ];
    }
    return [
      PopupMenuItem(
        glyph: AppGlyphs.checkCircle,
        label: strings.actionDirect,
        checked: rule.action == DesktopAppRuleAction.direct,
        onPressed: () => onActionChange(DesktopAppRuleAction.direct),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.block,
        label: strings.actionReject,
        checked: rule.action == DesktopAppRuleAction.reject,
        onPressed: () => onActionChange(DesktopAppRuleAction.reject),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.rules,
        label: strings.matchByName,
        checked: rule.matchType == DesktopAppMatchType.processName,
        section: const PopupMenuSection(),
        onPressed: () => onMatchTypeChange(DesktopAppMatchType.processName),
      ),
      if (item.processPath.isNotEmpty)
        PopupMenuItem(
          glyph: AppGlyphs.importFile,
          label: strings.matchByPath,
          checked: rule.matchType == DesktopAppMatchType.processPath,
          onPressed: () => onMatchTypeChange(DesktopAppMatchType.processPath),
        ),
      PopupMenuItem(
        glyph: AppGlyphs.delete,
        label: strings.removeRule,
        section: const PopupMenuSection(),
        onPressed: onRemove,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppBypassStrings.of(context);
    final colorScheme = context.colorScheme;
    final rule = item.rule;
    final subtitleText =
        rule?.matchType == DesktopAppMatchType.processPath &&
            item.processPath.isNotEmpty
        ? item.processPath
        : item.processName;
    final tagLabel = rule != null
        ? (rule.action == DesktopAppRuleAction.direct
              ? strings.directTag
              : strings.rejectTag)
        : (item.running ? strings.runningTag : null);
    final tagColor = rule != null
        ? (rule.action == DesktopAppRuleAction.direct
              ? colorScheme.success
              : colorScheme.warning)
        : colorScheme.primary;
    return ContextMenuRegion(
      menuItems: _menuItems(context),
      child: ListItem.checkbox(
        leading: _DesktopAppIcon(
          iconId: item.processPath.isNotEmpty
              ? item.processPath
              : item.processName,
          label: item.label,
          size: 40,
        ),
        title: Row(
          spacing: 6,
          children: [
            Flexible(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (tagLabel != null)
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: tagColor.withValues(alpha: 0.14),
                  shape: AppShape.xs,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  child: Text(
                    tagLabel,
                    maxLines: 1,
                    style: AppTextStyle.caption2
                        .of(context, emphasized: true)
                        .copyWith(color: tagColor),
                  ),
                ),
              ),
          ],
        ),
        subtitle: Text(
          subtitleText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        value: item.selected,
        onChanged: (_) => onToggle(),
      ),
    );
  }
}

class _DesktopAppIcon extends StatelessWidget implements ListLeadingSpace {
  final String iconId;
  final String label;
  final double size;

  const _DesktopAppIcon({
    required this.iconId,
    required this.label,
    required this.size,
  });

  double get _body => appIconBodyOf(size);

  @override
  ListLeadingFit leadingFitIn(BuildContext context) =>
      ListLeadingFit.ink(appIconMarginOf(size));

  Widget _buildWell(BuildContext context, Widget? icon) {
    if (icon != null) {
      return SizedBox.square(dimension: size, child: icon);
    }
    final initial = label.characters.firstOrNull?.toUpperCase() ?? '?';
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: InsetWell(
          size: _body,
          label: initial,
          style: AppTextStyle.subheadline.of(context, emphasized: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (iconId.isEmpty) {
      return _buildWell(context, null);
    }
    return OwnPackageIcon(
      packageName: iconId,
      size: size,
      builder: _buildWell,
    );
  }
}
