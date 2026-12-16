import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'desktop_app_bypass.dart';
import 'desktop_app_bypass_provider.dart';
import 'desktop_app_bypass_widgets.dart';
import 'desktop_app_scanner.dart';

class DesktopAppBypassView extends ConsumerStatefulWidget {
  const DesktopAppBypassView({super.key});

  @override
  ConsumerState<DesktopAppBypassView> createState() =>
      _DesktopAppBypassViewState();
}

class _DesktopAppBypassViewState extends ConsumerState<DesktopAppBypassView> {
  late final ScrollController _controller;
  List<DiscoveredDesktopApp> _discovered = const [];
  bool _scanning = true;
  bool _showSystemApps = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_refreshApps());
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _refreshApps() async {
    if (mounted) {
      setState(() => _scanning = true);
    }
    final zh = mounted && Localizations.localeOf(context).languageCode == 'zh';
    final recent = ref.read(requestsProvider).list;
    try {
      final list = await scanDesktopApps(recentConnections: recent, zh: zh);
      if (mounted) {
        setState(() {
          _discovered = list;
          _scanning = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _scanning = false);
      }
    }
  }

  Future<void> _pickExecutable() async {
    final file = await picker.pickerFile();
    final path = file?.path;
    if (path == null || path.isEmpty || !mounted) {
      return;
    }
    final exeName = Platform.isWindows
        ? p.windows.basename(path)
        : p.basename(path);
    if (exeName.isEmpty) {
      return;
    }
    final label = p.basenameWithoutExtension(exeName);
    ref
        .read(desktopAppBypassProvider.notifier)
        .upsertRule(
          DesktopAppRule(
            processName: exeName,
            processPath: path,
            label: label,
            matchType: DesktopAppMatchType.processName,
            action: DesktopAppRuleAction.direct,
          ),
        );
  }

  Future<void> _addManualProcess() async {
    final strings = AppBypassStrings.of(context);
    final raw = await dialogs.showCommonDialog<String>(
      context: context,
      child: EntryDialog<String>(
        title: strings.addManual,
        valueField: Field(label: strings.addManualHint, value: ''),
        toEntry: (value) => value.trim(),
      ),
    );
    if (raw == null || raw.isEmpty || !mounted) {
      return;
    }
    final isPath = raw.contains('\\') || raw.contains('/');
    final processName = isPath
        ? (Platform.isWindows ? p.windows.basename(raw) : p.basename(raw))
        : raw;
    if (processName.isEmpty) {
      return;
    }
    ref
        .read(desktopAppBypassProvider.notifier)
        .upsertRule(
          DesktopAppRule(
            processName: processName,
            processPath: isPath ? raw : '',
            label: p.basenameWithoutExtension(processName),
            matchType: isPath
                ? DesktopAppMatchType.processPath
                : DesktopAppMatchType.processName,
            action: DesktopAppRuleAction.direct,
          ),
        );
  }

  void _applyChinaPreset() {
    final strings = AppBypassStrings.of(context);
    final discoveredByKey = {
      for (final app in _discovered) app.normalizedKey: app,
    };
    final presets = [
      for (final preset in chinaCommonDesktopApps)
        DesktopAppRule(
          processName: preset.processName,
          processPath:
              discoveredByKey[preset.processName.toLowerCase()]?.processPath ??
              '',
          label: preset.labelFor(zh: strings.zh),
          matchType: DesktopAppMatchType.processName,
          action: DesktopAppRuleAction.direct,
        ),
    ];
    ref.read(desktopAppBypassProvider.notifier).applyPresets(presets);
    dialogs.showBanner(strings.presetApplied(presets.length));
  }

  Future<void> _confirmClearAll() async {
    final strings = AppBypassStrings.of(context);
    final confirmed = await dialogs.showMessage(
      message: TextSpan(text: strings.clearAllConfirm),
      destructive: true,
    );
    if (confirmed == true && mounted) {
      ref.read(desktopAppBypassProvider.notifier).clearAll();
    }
  }

  List<PopupMenuItem> _buildMenuItems(
    BuildContext context,
    DesktopAppBypassConfig config,
  ) {
    final strings = AppBypassStrings.of(context);
    return [
      PopupMenuItem(
        glyph: AppGlyphs.toggleOn,
        label: strings.enableRule,
        checked: config.enable,
        section: PopupMenuSection(title: strings.title),
        onPressed: () =>
            ref.read(desktopAppBypassProvider.notifier).setEnabled(true),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.toggle,
        label: strings.disableRule,
        checked: !config.enable,
        onPressed: () =>
            ref.read(desktopAppBypassProvider.notifier).setEnabled(false),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.sparkle,
        label: strings.applyChinaPreset,
        section: const PopupMenuSection(),
        onPressed: _applyChinaPreset,
      ),
      PopupMenuItem(
        glyph: AppGlyphs.importFile,
        label: strings.pickExe,
        onPressed: () => unawaited(_pickExecutable()),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.add,
        label: strings.addManual,
        onPressed: () => unawaited(_addManualProcess()),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.computer,
        label: strings.showSystemApps,
        checked: _showSystemApps,
        keepsOpen: true,
        section: const PopupMenuSection(),
        onPressed: () => setState(() => _showSystemApps = !_showSystemApps),
      ),
      if (config.rules.isNotEmpty)
        PopupMenuItem(
          glyph: AppGlyphs.clearAll,
          label: strings.clearAll,
          section: const PopupMenuSection(),
          onPressed: () => unawaited(_confirmClearAll()),
        ),
    ];
  }

  Widget _buildList(
    BuildContext context,
    List<DesktopAppRowData> rows,
    List<Widget> banners,
  ) {
    final total = banners.length + rows.length;
    final notifier = ref.read(desktopAppBypassProvider.notifier);
    return Scrollbar(
      controller: _controller,
      child: PrismListView(
        controller: _controller,
        padding: EdgeInsets.only(
          top: context.contentTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        itemCount: total,
        itemBuilder: (_, index) {
          if (index < banners.length) {
            return banners[index];
          }
          final item = rows[index - banners.length];
          return DesktopAppBypassRow(
            key: ValueKey(item.normalizedKey),
            item: item,
            onToggle: () => notifier.toggleApp(
              processName: item.processName,
              processPath: item.processPath,
              label: item.label,
            ),
            onActionChange: (action) =>
                notifier.setAction(item.processName, action),
            onMatchTypeChange: (matchType) =>
                notifier.setMatchType(item.processName, matchType),
            onRemove: () => notifier.removeRule(item.processName),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppBypassStrings.of(context);
    final config = ref.watch(desktopAppBypassProvider);
    final mode = ref.watch(
      patchClashConfigProvider.select((state) => state.mode),
    );
    final tunEnabled = ref.watch(
      patchClashConfigProvider.select((state) => state.tun.enable),
    );
    final searchQuery = SearchQuery(_query);
    final rows = mergeDesktopAppRows(
      config: config,
      discovered: _discovered,
      showSystemApps: _showSystemApps,
    ).whereMatches(searchQuery, (item) => item.searchFields).toList();
    final banners = <Widget>[
      if (mode != Mode.rule)
        DesktopAppBypassBanner(
          glyph: AppGlyphs.warning,
          message: strings.modeWarning,
          actionLabel: strings.switchToRule,
          warning: true,
          onAction: () =>
              ref.read(setupActionProvider.notifier).changeMode(Mode.rule),
        ),
      if (Platform.isWindows && !tunEnabled)
        DesktopAppBypassBanner(
          glyph: AppGlyphs.vpn,
          message: strings.tunHint,
          actionLabel: strings.enableTun,
          onAction: () => ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith.tun(enable: true)),
        ),
    ];
    return Scaffold(
      isLoading: _scanning,
      title: strings.title,
      searchState: AppBarSearchState(
        onSearch: (value) => setState(() => _query = value),
      ),
      searchInBar: true,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.importFile,
          tooltip: strings.pickExe,
          onPressed: () => unawaited(_pickExecutable()),
        ),
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: strings.refreshApps,
          onPressed: _scanning ? null : () => unawaited(_refreshApps()),
        ),
      ],
      menuItems: _buildMenuItems(context, config),
      body: FloatingFootBar(
        bar: DesktopAppBypassStatusBar(
          enabled: config.enable,
          activeCount: config.activeClashRules.length,
          onEnable: () =>
              ref.read(desktopAppBypassProvider.notifier).setEnabled(true),
        ),
        body: DisabledMask(
          status: !config.enable,
          child: NullStatusSwitcher(
            isLoading: _scanning && rows.isEmpty,
            isEmpty: rows.isEmpty && banners.isEmpty,
            isSearching: searchQuery.isNotEmpty,
            nullStatus: NullStatus(
              label: strings.noApps,
              illustration: NullStatusIllustration.apps,
            ),
            child: Builder(
              builder: (listContext) => _buildList(listContext, rows, banners),
            ),
          ),
        ),
      ),
    );
  }
}
