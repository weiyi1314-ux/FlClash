import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'speed_test_model.dart';
import 'speed_test_provider.dart';

class SpeedTestStrings {
  final bool zh;

  const SpeedTestStrings(this.zh);

  factory SpeedTestStrings.of(BuildContext context) {
    final code = Localizations.localeOf(context).languageCode;
    return SpeedTestStrings(code == 'zh');
  }

  String get speedTest => zh ? '节点测速' : 'Speed test';
  String get testCurrentNode => zh ? '测速当前节点' : 'Test current node';
  String get testCurrentGroup => zh ? '批量测速当前分组' : 'Speed test group';
  String get testThisNode => zh ? '测试上传/下载速度' : 'Test upload/download speed';
  String get stopSpeedTest => zh ? '停止测速' : 'Stop speed test';
  String get speedTestSettings => zh ? '测速设置' : 'Speed test settings';
  String get clearSpeedResults => zh ? '清除测速结果' : 'Clear speed results';
  String get downloadUrl => zh ? '下载测速地址' : 'Download test URL';
  String get uploadUrl => zh ? '上传测速地址' : 'Upload test URL';
  String get testDuration => zh ? '单向测速时长' : 'Duration per direction';
  String get maxUploadSize => zh ? '最大上传数据量' : 'Max upload payload';
  String get speedUnit => zh ? '速度显示单位' : 'Speed unit';
  String get speedFailed => zh ? '测速失败' : 'Failed';
  String get invalidUrl => zh ? '请输入有效的 http/https 地址' : 'Enter a valid URL';
  String get downloadLabel => zh ? '下载' : 'Download';
  String get uploadLabel => zh ? '上传' : 'Upload';
  String get waitingLabel => zh ? '等待测速…' : 'Queued...';
  String get downloadingLabel => zh ? '测下载中…' : 'Downloading...';
  String get uploadingLabel => zh ? '测上传中…' : 'Uploading...';
  String get tapToRetest => zh ? '点击重新测速' : 'Click to test again';
  String secondsText(int s) => zh ? '$s 秒' : '${s}s';
}

class ProxySpeedBadge extends ConsumerWidget {
  final Proxy proxy;
  final Alignment alignment;
  final bool compact;

  const ProxySpeedBadge({
    super.key,
    required this.proxy,
    this.alignment = Alignment.centerRight,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resolvedName = ref.watch(
      realSelectedProxyStateProvider(
        proxy.name,
      ).select((state) => state.proxyName),
    );
    final key = resolvedName.isNotEmpty ? resolvedName : proxy.name;
    final progress = ref.watch(
      speedTestProvider.select((state) => state.active[key]),
    );
    final result = ref.watch(
      speedTestProvider.select((state) => state.results[key]),
    );
    final showMbps = ref.watch(
      speedTestProvider.select((state) => state.config.showMbps),
    );
    if (progress == null && result == null) {
      return const SizedBox.shrink();
    }
    final strings = SpeedTestStrings.of(context);
    final slot = globalState.measure.textHeight(AppTextStyle.footnote);
    final colorScheme = context.colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 0),
      child: SizedBox(
        height: slot,
        child: Align(
          alignment: alignment,
          widthFactor: 1,
          child: progress != null
              ? _buildProgress(context, progress, showMbps, strings, slot)
              : _buildResult(
                  context,
                  ref,
                  result!,
                  showMbps,
                  strings,
                  colorScheme,
                ),
        ),
      ),
    );
  }

  Widget _buildProgress(
    BuildContext context,
    SpeedTestProgress progress,
    bool showMbps,
    SpeedTestStrings strings,
    double slot,
  ) {
    final colorScheme = context.colorScheme;
    if (progress.phase == SpeedTestPhase.queued) {
      return HoverTooltip(
        message: strings.waitingLabel,
        child: GlyphIcon(
          AppGlyphs.clock,
          size: slot * 0.85,
          color: colorScheme.onSurfaceVariant.opacity50,
        ),
      );
    }
    final isDown = progress.phase == SpeedTestPhase.downloading;
    final live = isDown
        ? progress.downloadBytesPerSec
        : progress.uploadBytesPerSec;
    final label = live != null
        ? '${isDown ? '↓' : '↑'}${formatSpeedValue(live, showMbps: showMbps, compact: true)}'
        : (isDown ? '↓…' : '↑…');
    return HoverTooltip(
      message: isDown ? strings.downloadingLabel : strings.uploadingLabel,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          ActivityIndicator(size: slot * 0.78),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption2
                .of(context, emphasized: true)
                .copyWith(color: colorScheme.primary),
          ),
        ],
      ),
    );
  }

  Widget _buildResult(
    BuildContext context,
    WidgetRef ref,
    ProxySpeedResult result,
    bool showMbps,
    SpeedTestStrings strings,
    ColorScheme colorScheme,
  ) {
    void retest() {
      ref.read(speedTestProvider.notifier).testProxy(proxy);
    }

    if (!result.hasSpeed) {
      return HoverTooltip(
        message: result.error ?? strings.speedFailed,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: retest,
          child: Text(
            strings.speedFailed,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption2
                .of(context, emphasized: true)
                .copyWith(color: colorScheme.error),
          ),
        ),
      );
    }
    final downShort = formatSpeedValue(
      result.downloadBytesPerSec,
      showMbps: showMbps,
      compact: true,
    );
    final upShort = formatSpeedValue(
      result.uploadBytesPerSec,
      showMbps: showMbps,
      compact: true,
    );
    final downFull = formatSpeedValue(
      result.downloadBytesPerSec,
      showMbps: false,
    );
    final downMbps = formatSpeedValue(
      result.downloadBytesPerSec,
      showMbps: true,
    );
    final upFull = formatSpeedValue(result.uploadBytesPerSec, showMbps: false);
    final upMbps = formatSpeedValue(result.uploadBytesPerSec, showMbps: true);
    final downLine = result.downloadBytesPerSec != null
        ? '${strings.downloadLabel}: $downFull ($downMbps)'
        : '${strings.downloadLabel}: ${result.downloadError ?? strings.speedFailed}';
    final upLine = result.uploadBytesPerSec != null
        ? '${strings.uploadLabel}: $upFull ($upMbps)'
        : '${strings.uploadLabel}: ${result.uploadError ?? strings.speedFailed}';
    final tooltip = '$downLine\n$upLine\n${strings.tapToRetest}';
    return HoverTooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: retest,
        child: Text(
          '↓$downShort ↑$upShort',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.caption2
              .of(context, emphasized: true)
              .copyWith(color: _speedColor(colorScheme, result)),
        ),
      ),
    );
  }

  Color _speedColor(ColorScheme colorScheme, ProxySpeedResult result) {
    final down = result.downloadBytesPerSec ?? 0;
    if (down >= 5 * 1024 * 1024) {
      return colorScheme.success;
    }
    if (down >= 1024 * 1024) {
      return colorScheme.warning;
    }
    return colorScheme.error;
  }
}

class ProxyGroupSpeedTestButton extends ConsumerWidget {
  final String groupName;

  const ProxyGroupSpeedTestButton({super.key, required this.groupName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isTesting = ref.watch(
      speedTestProvider.select(
        (state) => state.testingGroups.contains(groupName),
      ),
    );
    final strings = SpeedTestStrings.of(context);
    return IconButton(
      tooltip: isTesting ? strings.stopSpeedTest : strings.testCurrentGroup,
      onPressed: () {
        ref.read(speedTestProvider.notifier).testGroup(groupName);
      },
      icon: isTesting
          ? const ActivityIndicator(size: 20)
          : const GlyphIcon(AppGlyphs.speed),
    );
  }
}

class SpeedTestSettingsSheet extends ConsumerStatefulWidget {
  const SpeedTestSettingsSheet({super.key});

  @override
  ConsumerState<SpeedTestSettingsSheet> createState() =>
      _SpeedTestSettingsSheetState();
}

class _SpeedTestSettingsSheetState
    extends ConsumerState<SpeedTestSettingsSheet> {
  late final TextEditingController _downloadController;
  late final TextEditingController _uploadController;
  late int _durationSeconds;
  late int _maxUploadMb;
  late bool _showMbps;
  String? _error;

  @override
  void initState() {
    super.initState();
    final config = ref.read(speedTestProvider).config;
    _downloadController = TextEditingController(text: config.downloadUrl);
    _uploadController = TextEditingController(text: config.uploadUrl);
    _durationSeconds = config.durationSeconds;
    _maxUploadMb = config.maxUploadMb;
    _showMbps = config.showMbps;
  }

  @override
  void dispose() {
    _downloadController.dispose();
    _uploadController.dispose();
    super.dispose();
  }

  bool _isValidHttpUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null &&
        (uri.isScheme('http') || uri.isScheme('https')) &&
        uri.host.isNotEmpty;
  }

  void _handleReset() {
    setState(() {
      _downloadController.text = SpeedTestConfig.defaultDownloadUrl;
      _uploadController.text = SpeedTestConfig.defaultUploadUrl;
      _durationSeconds = SpeedTestConfig.defaultDurationSeconds;
      _maxUploadMb = SpeedTestConfig.defaultMaxUploadMb;
      _showMbps = false;
      _error = null;
    });
  }

  Future<void> _handleSave() async {
    final strings = SpeedTestStrings.of(context);
    final download = _downloadController.text.trim();
    final upload = _uploadController.text.trim();
    if (!_isValidHttpUrl(download) || !_isValidHttpUrl(upload)) {
      setState(() => _error = strings.invalidUrl);
      return;
    }
    final next = SpeedTestConfig(
      downloadUrl: download,
      uploadUrl: upload,
      durationSeconds: _durationSeconds,
      maxUploadMb: _maxUploadMb,
      showMbps: _showMbps,
    );
    await ref.read(speedTestProvider.notifier).updateConfig(next);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = SpeedTestStrings.of(context);
    final appLocalizations = context.appLocalizations;
    return FormPage(
      title: strings.speedTestSettings,
      onSave: _handleSave,
      error: _error,
      children: [
        generateSection(
          items: [
            FormRow(
              title: strings.downloadUrl,
              trailing: FormRowTextField(
                controller: _downloadController,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                onChanged: (_) {
                  if (_error != null) {
                    setState(() => _error = null);
                  }
                },
              ),
            ),
            FormRow(
              title: strings.uploadUrl,
              trailing: FormRowTextField(
                controller: _uploadController,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                onChanged: (_) {
                  if (_error != null) {
                    setState(() => _error = null);
                  }
                },
              ),
            ),
          ],
        ),
        generateSection(
          items: [
            ListItem<int>.options(
              title: Text(strings.testDuration),
              options: SpeedTestConfig.durationOptions,
              value: _durationSeconds,
              textBuilder: strings.secondsText,
              onChanged: (value) => setState(() => _durationSeconds = value),
            ),
            ListItem<int>.options(
              title: Text(strings.maxUploadSize),
              options: SpeedTestConfig.maxUploadMbOptions,
              value: _maxUploadMb,
              textBuilder: (value) => '$value MB',
              onChanged: (value) => setState(() => _maxUploadMb = value),
            ),
            ListItem<bool>.options(
              title: Text(strings.speedUnit),
              options: const [false, true],
              value: _showMbps,
              textBuilder: (mbps) => mbps ? 'Mbps' : 'MB/s',
              onChanged: (value) => setState(() => _showMbps = value),
            ),
          ],
        ),
        generateSection(
          last: true,
          items: [
            FormRow(
              title: appLocalizations.reset,
              onPressed: _handleReset,
            ),
          ],
        ),
      ],
    );
  }
}
