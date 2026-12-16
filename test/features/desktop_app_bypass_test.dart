import 'package:fl_clash/features/app_bypass/app_bypass.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DesktopAppRule', () {
    test('emits PROCESS-NAME or PROCESS-PATH rules for DIRECT and REJECT', () {
      const byName = DesktopAppRule(
        processName: 'WeChat.exe',
        processPath: r'C:\Program Files\Tencent\WeChat\WeChat.exe',
        label: '微信',
      );
      expect(byName.toClashRule()?.rawValue, 'PROCESS-NAME,WeChat.exe,DIRECT');

      final byPath = byName.copyWith(
        matchType: DesktopAppMatchType.processPath,
        action: DesktopAppRuleAction.reject,
      );
      expect(
        byPath.toClashRule()?.rawValue,
        r'PROCESS-PATH,C:\Program Files\Tencent\WeChat\WeChat.exe,REJECT',
      );

      final disabled = byName.copyWith(enabled: false);
      expect(disabled.toClashRule(), isNull);
    });
  });

  group('DesktopAppBypassConfig', () {
    test('round-trips JSON and deduplicates active rules', () {
      const config = DesktopAppBypassConfig(
        enable: true,
        rules: [
          DesktopAppRule(processName: 'WeChat.exe', label: '微信'),
          DesktopAppRule(processName: 'wechat.exe', label: '重复微信'),
          DesktopAppRule(
            processName: 'QQ.exe',
            label: 'QQ',
            action: DesktopAppRuleAction.reject,
          ),
        ],
      );
      final decoded = DesktopAppBypassConfig.fromJson(config.toJson());
      expect(decoded.enable, isTrue);
      expect(decoded.rules.length, 2);
      expect(
        decoded.activeClashRules.map((item) => item.rawValue).toList(),
        ['PROCESS-NAME,WeChat.exe,DIRECT', 'PROCESS-NAME,QQ.exe,REJECT'],
      );
      expect(decoded.isBypassed('WECHAT.EXE'), isTrue);
      expect(decoded.isBypassed('QQ.exe'), isFalse);

      final paused = decoded.copyWith(enable: false);
      expect(paused.activeClashRules, isEmpty);
      expect(paused.isBypassed('WeChat.exe'), isFalse);
    });
  });

  group('prependDesktopBypassRules', () {
    test('prepends unique bypass rules ahead of existing rules', () {
      final existing = [
        Rule.parse('PROCESS-NAME,WeChat.exe,DIRECT', id: 1),
        Rule.parse('MATCH,PROXY', id: 2),
      ];
      final bypass = [
        Rule.parse('PROCESS-NAME,WeChat.exe,DIRECT', id: -1),
        Rule.parse('PROCESS-NAME,DingTalk.exe,DIRECT', id: -2),
      ];
      final merged = prependDesktopBypassRules(existing, bypass);
      expect(
        merged.map((item) => item.rawValue).toList(),
        [
          'PROCESS-NAME,DingTalk.exe,DIRECT',
          'PROCESS-NAME,WeChat.exe,DIRECT',
          'MATCH,PROXY',
        ],
      );
    });
  });

  group('desktop_app_scanner helpers', () {
    test('extractExecutablePath parses DisplayIcon strings and skips installers', () {
      final env = {'PROGRAMFILES': r'C:\Program Files'};
      expect(
        extractExecutablePath(r'"C:\Program Files\Tencent\WeChat\WeChat.exe",0'),
        r'C:\Program Files\Tencent\WeChat\WeChat.exe',
      );
      expect(
        extractExecutablePath(r'%ProgramFiles%\App\demo.exe,-101', env),
        r'C:\Program Files\App\demo.exe',
      );
      expect(
        extractExecutablePath(r'C:\App\unins000.exe'),
        isNull,
      );
      expect(
        extractExecutablePath(r'C:\App\icon.ico'),
        isNull,
      );
    });

    test('isSystemDesktopProcess flags Windows system binaries and FlClash', () {
      expect(isSystemDesktopProcess('svchost.exe', ''), isTrue);
      expect(isSystemDesktopProcess('FlClashCore.exe', ''), isTrue);
      expect(
        isSystemDesktopProcess('foo.exe', r'C:\Windows\System32\foo.exe'),
        isTrue,
      );
      expect(
        isSystemDesktopProcess('WeChat.exe', r'C:\Program Files\WeChat\WeChat.exe'),
        isFalse,
      );
    });
  });
}
