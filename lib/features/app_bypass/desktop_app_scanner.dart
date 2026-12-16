import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'desktop_app_bypass.dart';

@immutable
class DiscoveredDesktopApp {
  final String processName;
  final String processPath;
  final String label;
  final bool running;
  final bool systemApp;
  final bool preset;

  const DiscoveredDesktopApp({
    required this.processName,
    this.processPath = '',
    required this.label,
    this.running = false,
    this.systemApp = false,
    this.preset = false,
  });

  String get normalizedKey => processName.trim().toLowerCase();
}

const _windowsSystemProcessNames = <String>{
  'system',
  'registry',
  'memory compression',
  'smss.exe',
  'csrss.exe',
  'wininit.exe',
  'services.exe',
  'lsass.exe',
  'svchost.exe',
  'fontdrvhost.exe',
  'winlogon.exe',
  'dwm.exe',
  'conhost.exe',
  'sihost.exe',
  'ctfmon.exe',
  'taskhostw.exe',
  'explorer.exe',
  'runtimebroker.exe',
  'dllhost.exe',
  'searchhost.exe',
  'searchindexer.exe',
  'shellexperiencehost.exe',
  'startmenuexperiencehost.exe',
  'applicationframehost.exe',
  'textinputhost.exe',
  'audiodg.exe',
  'spoolsv.exe',
  'wmiprvse.exe',
  'msmpeng.exe',
  'mpdefendercoreservice.exe',
  'securityhealthservice.exe',
  'securityhealthsystray.exe',
  'smartscreen.exe',
  'backgroundtaskhost.exe',
  'flclash.exe',
  'flclashcore.exe',
  'flclashhelperservice.exe',
};

const _installerExePrefixes = [
  'unins',
  'uninstall',
  'setup',
  'install',
  'update',
  'updater',
  'msiexec',
];

bool isSystemDesktopProcess(String processName, String processPath) {
  final lowerName = processName.trim().toLowerCase();
  if (lowerName.isEmpty || _windowsSystemProcessNames.contains(lowerName)) {
    return true;
  }
  final normalizedPath = processPath.replaceAll('/', '\\').toLowerCase();
  if (normalizedPath.contains('\\windows\\system32\\') ||
      normalizedPath.contains('\\windows\\syswow64\\') ||
      normalizedPath.contains('\\windows\\systemapps\\') ||
      normalizedPath.contains('\\windows\\immersivecontrolpanel\\')) {
    return true;
  }
  return false;
}

String? extractExecutablePath(String raw, [Map<String, String>? env]) {
  var value = raw.trim();
  if (value.isEmpty) {
    return null;
  }
  if (value.startsWith('"')) {
    final closing = value.indexOf('"', 1);
    value = closing > 1 ? value.substring(1, closing) : value.substring(1);
  } else {
    final comma = value.lastIndexOf(',');
    if (comma > 0) {
      final tail = value.substring(comma + 1).trim();
      if (int.tryParse(tail) != null) {
        value = value.substring(0, comma).trim();
      }
    }
  }
  value = _expandWindowsEnvVars(value, env ?? Platform.environment).trim();
  if (!value.toLowerCase().endsWith('.exe')) {
    return null;
  }
  final base = p.windows.basename(value).toLowerCase();
  for (final prefix in _installerExePrefixes) {
    if (base.startsWith(prefix)) {
      return null;
    }
  }
  return value;
}

String _expandWindowsEnvVars(String input, Map<String, String> env) {
  if (!input.contains('%')) {
    return input;
  }
  final lowerEnv = <String, String>{
    for (final entry in env.entries) entry.key.toLowerCase(): entry.value,
  };
  return input.replaceAllMapped(RegExp(r'%([^%]+)%'), (match) {
    final name = match.group(1);
    if (name == null) {
      return match.group(0)!;
    }
    return lowerEnv[name.toLowerCase()] ?? match.group(0)!;
  });
}

Future<List<DiscoveredDesktopApp>> scanDesktopApps({
  Iterable<TrackerInfo> recentConnections = const [],
  required bool zh,
}) async {
  final scanned = Platform.isWindows
      ? await Isolate.run(_scanWindowsAppsIsolate)
      : const <_RawDesktopApp>[];
  final merged = <String, _MutableApp>{};

  void upsert({
    required String processName,
    String processPath = '',
    String label = '',
    bool running = false,
    bool preset = false,
  }) {
    final trimmedName = processName.trim();
    if (trimmedName.isEmpty) {
      return;
    }
    final key = trimmedName.toLowerCase();
    final existing = merged[key];
    if (existing == null) {
      merged[key] = _MutableApp(
        processName: trimmedName,
        processPath: processPath.trim(),
        label: label.trim(),
        running: running,
        preset: preset,
      );
      return;
    }
    if (existing.processPath.isEmpty && processPath.trim().isNotEmpty) {
      existing.processPath = processPath.trim();
    }
    if (label.trim().isNotEmpty &&
        (existing.label.isEmpty ||
            existing.label.toLowerCase() ==
                p.basenameWithoutExtension(existing.processName).toLowerCase() ||
            preset)) {
      existing.label = label.trim();
    }
    if (running) {
      existing.running = true;
    }
    if (preset) {
      existing.preset = true;
    }
  }

  for (final item in scanned) {
    upsert(
      processName: item.processName,
      processPath: item.processPath,
      label: item.label,
      running: item.running,
    );
  }

  for (final tracker in recentConnections) {
    final name = tracker.metadata.process.trim();
    final path = tracker.metadata.processPath.trim();
    if (name.isEmpty) {
      continue;
    }
    upsert(
      processName: name,
      processPath: path,
      label: p.basenameWithoutExtension(name),
      running: tracker.isActive,
    );
  }

  for (final preset in chinaCommonDesktopApps) {
    upsert(
      processName: preset.processName,
      label: preset.labelFor(zh: zh),
      preset: true,
    );
  }

  final list = [
    for (final item in merged.values)
      DiscoveredDesktopApp(
        processName: item.processName,
        processPath: item.processPath,
        label: item.label.isNotEmpty
            ? item.label
            : p.basenameWithoutExtension(item.processName),
        running: item.running,
        systemApp: !item.preset &&
            isSystemDesktopProcess(item.processName, item.processPath),
        preset: item.preset,
      ),
  ];

  list.sort(_compareDiscoveredApps);
  return list;
}

int _compareDiscoveredApps(DiscoveredDesktopApp a, DiscoveredDesktopApp b) {
  final runCmp = (b.running ? 1 : 0).compareTo(a.running ? 1 : 0);
  if (runCmp != 0) {
    return runCmp;
  }
  final pathCmp = (b.processPath.isNotEmpty ? 1 : 0).compareTo(
    a.processPath.isNotEmpty ? 1 : 0,
  );
  if (pathCmp != 0) {
    return pathCmp;
  }
  final presetCmp = (b.preset ? 1 : 0).compareTo(a.preset ? 1 : 0);
  if (presetCmp != 0) {
    return presetCmp;
  }
  return a.label.toLowerCase().compareTo(b.label.toLowerCase());
}

class _MutableApp {
  String processName;
  String processPath;
  String label;
  bool running;
  bool preset;

  _MutableApp({
    required this.processName,
    required this.processPath,
    required this.label,
    required this.running,
    required this.preset,
  });
}

@immutable
class _RawDesktopApp {
  final String processName;
  final String processPath;
  final String label;
  final bool running;

  const _RawDesktopApp({
    required this.processName,
    required this.processPath,
    required this.label,
    required this.running,
  });
}

List<_RawDesktopApp> _scanWindowsAppsIsolate() {
  final results = <_RawDesktopApp>[];
  try {
    results.addAll(_enumRunningWindowsProcesses());
  } catch (_) {}
  try {
    results.addAll(_enumInstalledWindowsApps());
  } catch (_) {}
  return results;
}

final class _ProcessEntry32W extends Struct {
  @Uint32()
  external int dwSize;

  @Uint32()
  external int cntUsage;

  @Uint32()
  external int th32ProcessID;

  @IntPtr()
  external int th32DefaultHeapID;

  @Uint32()
  external int th32ModuleID;

  @Uint32()
  external int cntThreads;

  @Uint32()
  external int th32ParentProcessID;

  @Int32()
  external int pcPriClassBase;

  @Uint32()
  external int dwFlags;

  @Array(260)
  external Array<Uint16> szExeFile;
}

typedef _CreateToolhelp32SnapshotNative =
    IntPtr Function(Uint32 dwFlags, Uint32 th32ProcessID);
typedef _CreateToolhelp32SnapshotDart =
    int Function(int dwFlags, int th32ProcessID);

typedef _Process32WalkNative =
    Int32 Function(IntPtr hSnapshot, Pointer<_ProcessEntry32W> lppe);
typedef _Process32WalkDart =
    int Function(int hSnapshot, Pointer<_ProcessEntry32W> lppe);

typedef _OpenProcessNative =
    IntPtr Function(
      Uint32 dwDesiredAccess,
      Int32 bInheritHandle,
      Uint32 dwProcessId,
    );
typedef _OpenProcessDart =
    int Function(int dwDesiredAccess, int bInheritHandle, int dwProcessId);

typedef _QueryFullProcessImageNameWNative =
    Int32 Function(
      IntPtr hProcess,
      Uint32 dwFlags,
      Pointer<Utf16> lpExeName,
      Pointer<Uint32> lpdwSize,
    );
typedef _QueryFullProcessImageNameWDart =
    int Function(
      int hProcess,
      int dwFlags,
      Pointer<Utf16> lpExeName,
      Pointer<Uint32> lpdwSize,
    );

typedef _CloseHandleNative = Int32 Function(IntPtr hObject);
typedef _CloseHandleDart = int Function(int hObject);

List<_RawDesktopApp> _enumRunningWindowsProcesses() {
  const th32csSnapProcess = 0x00000002;
  const processQueryLimitedInfo = 0x1000;
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final createSnapshot = kernel32
      .lookupFunction<
        _CreateToolhelp32SnapshotNative,
        _CreateToolhelp32SnapshotDart
      >('CreateToolhelp32Snapshot');
  final process32First = kernel32
      .lookupFunction<_Process32WalkNative, _Process32WalkDart>(
        'Process32FirstW',
      );
  final process32Next = kernel32
      .lookupFunction<_Process32WalkNative, _Process32WalkDart>(
        'Process32NextW',
      );
  final openProcess = kernel32
      .lookupFunction<_OpenProcessNative, _OpenProcessDart>('OpenProcess');
  final queryImageName = kernel32
      .lookupFunction<
        _QueryFullProcessImageNameWNative,
        _QueryFullProcessImageNameWDart
      >('QueryFullProcessImageNameW');
  final closeHandle = kernel32
      .lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');

  final snapshot = createSnapshot(th32csSnapProcess, 0);
  if (snapshot == -1 || snapshot == 0) {
    return const [];
  }
  final entry = calloc<_ProcessEntry32W>();
  final pathBuf = calloc<Uint16>(1024);
  final pathLen = calloc<Uint32>();
  final out = <_RawDesktopApp>[];
  try {
    entry.ref.dwSize = sizeOf<_ProcessEntry32W>();
    var ok = process32First(snapshot, entry);
    while (ok != 0) {
      final exeName = _readUtf16Array(entry.ref.szExeFile, 260);
      final pid = entry.ref.th32ProcessID;
      if (exeName.isNotEmpty && pid > 0) {
        var fullPath = '';
        final proc = openProcess(processQueryLimitedInfo, 0, pid);
        if (proc != 0) {
          try {
            pathLen.value = 1024;
            if (queryImageName(proc, 0, pathBuf.cast<Utf16>(), pathLen) != 0 &&
                pathLen.value > 0) {
              fullPath = pathBuf.cast<Utf16>().toDartString(
                length: pathLen.value,
              );
            }
          } finally {
            closeHandle(proc);
          }
        }
        out.add(
          _RawDesktopApp(
            processName: exeName,
            processPath: fullPath,
            label: p.windows.basenameWithoutExtension(exeName),
            running: true,
          ),
        );
      }
      entry.ref.dwSize = sizeOf<_ProcessEntry32W>();
      ok = process32Next(snapshot, entry);
    }
  } finally {
    calloc.free(entry);
    calloc.free(pathBuf);
    calloc.free(pathLen);
    closeHandle(snapshot);
  }
  return out;
}

String _readUtf16Array(Array<Uint16> array, int maxLength) {
  final units = <int>[];
  for (var i = 0; i < maxLength; i++) {
    final unit = array[i];
    if (unit == 0) {
      break;
    }
    units.add(unit);
  }
  return String.fromCharCodes(units);
}

typedef _RegOpenKeyExWNative =
    Int32 Function(
      IntPtr hKey,
      Pointer<Utf16> lpSubKey,
      Uint32 ulOptions,
      Uint32 samDesired,
      Pointer<IntPtr> phkResult,
    );
typedef _RegOpenKeyExWDart =
    int Function(
      int hKey,
      Pointer<Utf16> lpSubKey,
      int ulOptions,
      int samDesired,
      Pointer<IntPtr> phkResult,
    );

typedef _RegEnumKeyExWNative =
    Int32 Function(
      IntPtr hKey,
      Uint32 dwIndex,
      Pointer<Utf16> lpName,
      Pointer<Uint32> lpcchName,
      Pointer<Uint32> lpReserved,
      Pointer<Utf16> lpClass,
      Pointer<Uint32> lpcchClass,
      Pointer<Void> lpftLastWriteTime,
    );
typedef _RegEnumKeyExWDart =
    int Function(
      int hKey,
      int dwIndex,
      Pointer<Utf16> lpName,
      Pointer<Uint32> lpcchName,
      Pointer<Uint32> lpReserved,
      Pointer<Utf16> lpClass,
      Pointer<Uint32> lpcchClass,
      Pointer<Void> lpftLastWriteTime,
    );

typedef _RegQueryValueExWNative =
    Int32 Function(
      IntPtr hKey,
      Pointer<Utf16> lpValueName,
      Pointer<Uint32> lpReserved,
      Pointer<Uint32> lpType,
      Pointer<Uint8> lpData,
      Pointer<Uint32> lpcbData,
    );
typedef _RegQueryValueExWDart =
    int Function(
      int hKey,
      Pointer<Utf16> lpValueName,
      Pointer<Uint32> lpReserved,
      Pointer<Uint32> lpType,
      Pointer<Uint8> lpData,
      Pointer<Uint32> lpcbData,
    );

typedef _RegCloseKeyNative = Int32 Function(IntPtr hKey);
typedef _RegCloseKeyDart = int Function(int hKey);

List<_RawDesktopApp> _enumInstalledWindowsApps() {
  const hkeyCurrentUser = -0x7FFFFFFF;
  const hkeyLocalMachine = -0x7FFFFFFE;
  const keyRead = 0x20019;
  const roots = <(int, String)>[
    (
      hkeyLocalMachine,
      r'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    ),
    (
      hkeyLocalMachine,
      r'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    ),
    (
      hkeyCurrentUser,
      r'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    ),
  ];

  final advapi32 = DynamicLibrary.open('advapi32.dll');
  final regOpenKeyEx = advapi32
      .lookupFunction<_RegOpenKeyExWNative, _RegOpenKeyExWDart>('RegOpenKeyExW');
  final regEnumKeyEx = advapi32
      .lookupFunction<_RegEnumKeyExWNative, _RegEnumKeyExWDart>('RegEnumKeyExW');
  final regQueryValueEx = advapi32
      .lookupFunction<_RegQueryValueExWNative, _RegQueryValueExWDart>(
        'RegQueryValueExW',
      );
  final regCloseKey = advapi32
      .lookupFunction<_RegCloseKeyNative, _RegCloseKeyDart>('RegCloseKey');

  final out = <_RawDesktopApp>[];
  final env = Platform.environment;
  for (final (hive, subPath) in roots) {
    _scanUninstallHive(
      hive: hive,
      subPath: subPath,
      keyRead: keyRead,
      env: env,
      regOpenKeyEx: regOpenKeyEx,
      regEnumKeyEx: regEnumKeyEx,
      regQueryValueEx: regQueryValueEx,
      regCloseKey: regCloseKey,
      out: out,
    );
  }
  return out;
}

void _scanUninstallHive({
  required int hive,
  required String subPath,
  required int keyRead,
  required Map<String, String> env,
  required _RegOpenKeyExWDart regOpenKeyEx,
  required _RegEnumKeyExWDart regEnumKeyEx,
  required _RegQueryValueExWDart regQueryValueEx,
  required _RegCloseKeyDart regCloseKey,
  required List<_RawDesktopApp> out,
}) {
  final subPathPtr = subPath.toNativeUtf16();
  final rootHandlePtr = calloc<IntPtr>();
  try {
    if (regOpenKeyEx(hive, subPathPtr, 0, keyRead, rootHandlePtr) != 0) {
      return;
    }
    final rootHandle = rootHandlePtr.value;
    final nameBuf = calloc<Uint16>(256);
    final nameLen = calloc<Uint32>();
    final childHandlePtr = calloc<IntPtr>();
    try {
      var index = 0;
      while (true) {
        nameLen.value = 256;
        final status = regEnumKeyEx(
          rootHandle,
          index,
          nameBuf.cast<Utf16>(),
          nameLen,
          nullptr,
          nullptr,
          nullptr,
          nullptr,
        );
        if (status != 0) {
          break;
        }
        index++;
        final subName = nameBuf.cast<Utf16>().toDartString(
          length: nameLen.value,
        );
        final subNamePtr = subName.toNativeUtf16();
        try {
          if (regOpenKeyEx(
                rootHandle,
                subNamePtr,
                0,
                keyRead,
                childHandlePtr,
              ) !=
              0) {
            continue;
          }
          final childHandle = childHandlePtr.value;
          try {
            final displayName = _readRegString(
              childHandle,
              'DisplayName',
              regQueryValueEx,
            );
            final displayIcon = _readRegString(
              childHandle,
              'DisplayIcon',
              regQueryValueEx,
            );
            if (displayName == null ||
                displayName.trim().isEmpty ||
                displayIcon == null) {
              continue;
            }
            final exePath = extractExecutablePath(displayIcon, env);
            if (exePath == null || !File(exePath).existsSync()) {
              continue;
            }
            final exeName = p.windows.basename(exePath);
            if (exeName.isEmpty) {
              continue;
            }
            out.add(
              _RawDesktopApp(
                processName: exeName,
                processPath: exePath,
                label: displayName.trim(),
                running: false,
              ),
            );
          } finally {
            regCloseKey(childHandle);
          }
        } finally {
          calloc.free(subNamePtr);
        }
      }
    } finally {
      calloc.free(nameBuf);
      calloc.free(nameLen);
      calloc.free(childHandlePtr);
      regCloseKey(rootHandle);
    }
  } finally {
    calloc.free(subPathPtr);
    calloc.free(rootHandlePtr);
  }
}

String? _readRegString(
  int hKey,
  String valueName,
  _RegQueryValueExWDart regQueryValueEx,
) {
  const regSz = 1;
  const regExpandSz = 2;
  final namePtr = valueName.toNativeUtf16();
  final typePtr = calloc<Uint32>();
  final sizePtr = calloc<Uint32>();
  try {
    if (regQueryValueEx(hKey, namePtr, nullptr, typePtr, nullptr, sizePtr) !=
        0) {
      return null;
    }
    final type = typePtr.value;
    final byteLen = sizePtr.value;
    if ((type != regSz && type != regExpandSz) ||
        byteLen < 2 ||
        byteLen > 8192) {
      return null;
    }
    final dataPtr = calloc<Uint8>(byteLen + 2);
    try {
      sizePtr.value = byteLen;
      if (regQueryValueEx(hKey, namePtr, nullptr, typePtr, dataPtr, sizePtr) !=
          0) {
        return null;
      }
      return dataPtr.cast<Utf16>().toDartString();
    } finally {
      calloc.free(dataPtr);
    }
  } finally {
    calloc.free(namePtr);
    calloc.free(typePtr);
    calloc.free(sizePtr);
  }
}
