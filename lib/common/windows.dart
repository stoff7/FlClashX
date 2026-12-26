import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flclashx/common/common.dart';
import 'package:flclashx/enum/enum.dart';
import 'package:path/path.dart';
import 'package:win32/win32.dart';

class Windows {
  factory Windows() {
    _instance ??= Windows._internal();
    return _instance!;
  }

  Windows._internal() {
    _shell32 = DynamicLibrary.open('shell32.dll');
    try {
      _uxtheme = DynamicLibrary.open('uxtheme.dll');
    } catch (e) {
      // Ignore if uxtheme.dll is not available
    }
  }
  static Windows? _instance;
  late DynamicLibrary _shell32;
  late DynamicLibrary _uxtheme;

  bool _readThemeValue(String valueName) {
    try {
      return using((arena) {
        final keyPath =
            r'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
                .toNativeUtf16(allocator: arena);
        final valueNamePtr = valueName.toNativeUtf16(allocator: arena);
        final phkResult = arena<HKEY>();

        var result = RegOpenKeyEx(HKEY_CURRENT_USER, keyPath, 0, KEY_READ, phkResult);
        if (result != ERROR_SUCCESS) return false;

        final hKey = phkResult.value;
        final data = arena<DWORD>();
        final dataSize = arena<DWORD>();
        dataSize.value = sizeOf<DWORD>();

        result = RegQueryValueEx(hKey, valueNamePtr, nullptr, nullptr, data.cast(), dataSize);
        RegCloseKey(hKey);
        if (result != ERROR_SUCCESS) return false;

        return data.value == 0;
      });
    } catch (e) {
      return false;
    }
  }

  bool isDarkMode() => _readThemeValue('AppsUseLightTheme');

  bool isSystemDarkMode() => _readThemeValue('SystemUsesLightTheme');

  void enableDarkModeForApp() {
    try {
      final isDark = isDarkMode();
      if (!isDark) return;

      try {
        final kernel32 = DynamicLibrary.open('kernel32.dll');
        final moduleName = 'uxtheme.dll'.toNativeUtf16();

        final getProcAddressFunc = kernel32.lookupFunction<
            IntPtr Function(IntPtr hModule, Pointer<Utf8> lpProcName),
            int Function(
                int hModule, Pointer<Utf8> lpProcName)>('GetProcAddress');

        final getModuleHandleFunc = kernel32.lookupFunction<
            IntPtr Function(Pointer<Utf16> lpModuleName),
            int Function(Pointer<Utf16> lpModuleName)>('GetModuleHandleW');

        final uxthemeHandle = getModuleHandleFunc(moduleName);
        calloc.free(moduleName);

        if (uxthemeHandle != 0) {
          final ordinal135 = Pointer<Utf8>.fromAddress(135);
          final setPreferredAppModePtr =
              getProcAddressFunc(uxthemeHandle, ordinal135);

          if (setPreferredAppModePtr != 0) {
            final setPreferredAppMode =
                Pointer<NativeFunction<Int32 Function(Int32)>>.fromAddress(
                        setPreferredAppModePtr)
                    .asFunction<int Function(int)>();
            setPreferredAppMode(1);
          } else {
            final ordinal133 = Pointer<Utf8>.fromAddress(133);
            final allowDarkModePtr =
                getProcAddressFunc(uxthemeHandle, ordinal133);

            if (allowDarkModePtr != 0) {
              final allowDarkModeForApp =
                  Pointer<NativeFunction<Int32 Function(Int32)>>.fromAddress(
                          allowDarkModePtr)
                      .asFunction<int Function(int)>();
              allowDarkModeForApp(1); // TRUE
            }
          }

          // Ordinal 136 = FlushMenuThemes
          final ordinal136 = Pointer<Utf8>.fromAddress(136);
          final flushMenuThemesPtr =
              getProcAddressFunc(uxthemeHandle, ordinal136);

          if (flushMenuThemesPtr != 0) {
            final flushMenuThemes =
                Pointer<NativeFunction<Void Function()>>.fromAddress(
                        flushMenuThemesPtr)
                    .asFunction<void Function()>();
            flushMenuThemes();
          }
        }
      } catch (_) {
      // FFI call may fail on unsupported Windows versions
    }
    } catch (_) {
      // FFI call may fail on unsupported Windows versions
    }
  }

  void applyDarkModeToMenu(int hwnd) {
    if (hwnd == 0) return;

    try {
      final isDark = isDarkMode();

      final themeName = isDark ? 'DarkMode_Explorer'.toNativeUtf16() : nullptr;

      try {
        final setWindowTheme = _uxtheme.lookupFunction<
            Int32 Function(IntPtr hwnd, Pointer<Utf16> pszSubAppName,
                Pointer<Utf16> pszSubIdList),
            int Function(int hwnd, Pointer<Utf16> pszSubAppName,
                Pointer<Utf16> pszSubIdList)>('SetWindowTheme');

        setWindowTheme(hwnd, themeName, nullptr);
      } catch (_) {
      // FFI call may fail on unsupported Windows versions
    }

      if (themeName != nullptr) {
        calloc.free(themeName);
      }
    } catch (_) {
      // FFI call may fail on unsupported Windows versions
    }
  }

  bool runas(String command, String arguments) {
    final commandPtr = command.toNativeUtf16();
    final argumentsPtr = arguments.toNativeUtf16();
    final operationPtr = 'runas'.toNativeUtf16();

    final shellExecute = _shell32.lookupFunction<
        Int32 Function(
            Pointer<Utf16> hwnd,
            Pointer<Utf16> lpOperation,
            Pointer<Utf16> lpFile,
            Pointer<Utf16> lpParameters,
            Pointer<Utf16> lpDirectory,
            Int32 nShowCmd),
        int Function(
            Pointer<Utf16> hwnd,
            Pointer<Utf16> lpOperation,
            Pointer<Utf16> lpFile,
            Pointer<Utf16> lpParameters,
            Pointer<Utf16> lpDirectory,
            int nShowCmd)>('ShellExecuteW');

    final result = shellExecute(
      nullptr,
      operationPtr,
      commandPtr,
      argumentsPtr,
      nullptr,
      0, // SW_HIDE
    );

    calloc.free(commandPtr);
    calloc.free(argumentsPtr);
    calloc.free(operationPtr);

    commonPrint.log("windows runas: $command $arguments resultCode:$result");

    if (result <= 32) {
      return false;
    }
    return true;
  }

  Future<WindowsHelperServiceStatus> checkService() async {
    try {
      if (await request.pingHelper()) {
        return WindowsHelperServiceStatus.running;
      }
    } catch (_) {
      // Fall through to SCM status query.
    }
    return using((arena) {
      final scm = OpenSCManager(nullptr, nullptr, SC_MANAGER_CONNECT);
      if (scm == 0) {
        return WindowsHelperServiceStatus.none;
      }
      try {
        final serviceNamePtr = appHelperService.toNativeUtf16(allocator: arena);
        final svc = OpenService(scm, serviceNamePtr, SERVICE_QUERY_STATUS);
        if (svc == 0) {
          return WindowsHelperServiceStatus.none;
        }
        try {
          final statusPtr = arena<SERVICE_STATUS>();
          if (QueryServiceStatus(svc, statusPtr) != 0 &&
              statusPtr.ref.dwCurrentState == SERVICE_RUNNING) {
            return WindowsHelperServiceStatus.presence;
          }
          return WindowsHelperServiceStatus.presence;
        } finally {
          CloseServiceHandle(svc);
        }
      } finally {
        CloseServiceHandle(scm);
      }
    });
  }

  int? _queryServiceStateNative() => using((arena) {
        final scm = OpenSCManager(nullptr, nullptr, SC_MANAGER_CONNECT);
        if (scm == 0) return null;
        try {
          final serviceNamePtr = appHelperService.toNativeUtf16(allocator: arena);
          final svc = OpenService(scm, serviceNamePtr, SERVICE_QUERY_STATUS);
          if (svc == 0) return null;
          try {
            final statusPtr = arena<SERVICE_STATUS>();
            if (QueryServiceStatus(svc, statusPtr) == 0) return null;
            return statusPtr.ref.dwCurrentState;
          } finally {
            CloseServiceHandle(svc);
          }
        } finally {
          CloseServiceHandle(scm);
        }
      });

  bool _startServiceNative() => using((arena) {
        final scm = OpenSCManager(nullptr, nullptr, SC_MANAGER_CONNECT);
        if (scm == 0) return false;
        try {
          final serviceNamePtr = appHelperService.toNativeUtf16(allocator: arena);
          final svc = OpenService(
            scm,
            serviceNamePtr,
            SERVICE_START | SERVICE_QUERY_STATUS,
          );
          if (svc == 0) return false;
          try {
            return StartService(svc, 0, nullptr) != 0;
          } finally {
            CloseServiceHandle(svc);
          }
        } finally {
          CloseServiceHandle(scm);
        }
      });

  bool _stopServiceNative() => using((arena) {
        final scm = OpenSCManager(nullptr, nullptr, SC_MANAGER_CONNECT);
        if (scm == 0) return false;
        try {
          final serviceNamePtr = appHelperService.toNativeUtf16(allocator: arena);
          final svc = OpenService(
            scm,
            serviceNamePtr,
            SERVICE_STOP | SERVICE_QUERY_STATUS,
          );
          if (svc == 0) return false;
          try {
            final statusPtr = arena<SERVICE_STATUS>();
            return ControlService(svc, SERVICE_CONTROL_STOP, statusPtr) != 0;
          } finally {
            CloseServiceHandle(svc);
          }
        } finally {
          CloseServiceHandle(scm);
        }
      });

  Future<bool> _waitForHelperReady({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final timer = Stopwatch()..start();
    while (timer.elapsed < timeout) {
      if (await request.pingHelper()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    return false;
  }

  /// Install the helper service (requires UAC elevation).
  /// Stops any existing service synchronously, updates its binary path, starts
  /// it hidden, and waits until the helper pipe responds.
  Future<bool> installService() async {
    final status = await checkService();

    if (status == WindowsHelperServiceStatus.running) {
      return true;
    }

    final command = [
      "/c",
      if (status == WindowsHelperServiceStatus.presence) ...[
        "net",
        "stop",
        appHelperService,
        "&",
      ],
      "sc",
      status == WindowsHelperServiceStatus.presence ? "config" : "create",
      appHelperService,
      'binPath= "\\"${appPath.helperPath}\\""',
      'start= auto',
      "&",
      "net",
      "start",
      appHelperService,
    ].join(" ");

    final res = runas("cmd.exe", command);
    if (!res) return false;

    return _waitForHelperReady();
  }

  /// Try to start an existing service without UAC.
  /// Returns true if the service was started successfully or is already running.
  /// Returns false if the service is not installed, stale, or failed to start.
  Future<bool> tryStartExistingService() async {
    final status = await checkService();

    if (status == WindowsHelperServiceStatus.running) {
      return true;
    }

    if (status == WindowsHelperServiceStatus.none) {
      return false;
    }

    // If SCM says the service is already running but pingHelper() failed, the
    // installed helper is stale or mismatched — reinstall/restart via UAC.
    if (_queryServiceStateNative() == SERVICE_RUNNING) {
      return false;
    }

    if (_startServiceNative()) {
      return _waitForHelperReady(timeout: const Duration(seconds: 3));
    }

    return false;
  }

  /// Register the service - will request UAC only if service is not installed.
  /// If the service is already installed, it will try to start it without UAC.
  Future<bool> registerService() async {
    // First, try to start existing service without UAC
    if (await tryStartExistingService()) {
      return true;
    }

    // Service not installed or couldn't start - need to install with UAC
    return installService();
  }

  Future<bool> startService() async {
    final status = await checkService();

    if (status == WindowsHelperServiceStatus.running) {
      return true;
    }

    if (status == WindowsHelperServiceStatus.none) {
      return false;
    }

    if (_startServiceNative()) {
      return _waitForHelperReady(timeout: const Duration(seconds: 3));
    }

    return false;
  }

  Future<bool> stopService() async {
    final status = await checkService();

    if (status == WindowsHelperServiceStatus.none) {
      return true;
    }

    if (_stopServiceNative()) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return true;
    }

    return false;
  }

  Future<bool> registerTask(String appName) async {
    final taskXml = '''
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <Principals>
    <Principal id="Author">
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Triggers>
    <LogonTrigger/>
  </Triggers>
  <Settings>
    <MultipleInstancesPolicy>Parallel</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>false</AllowHardTerminate>
    <StartWhenAvailable>false</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT72H</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>"${Platform.resolvedExecutable}"</Command>
    </Exec>
  </Actions>
</Task>''';
    final taskPath = join(await appPath.tempPath, "task.xml");
    await File(taskPath).create(recursive: true);
    await File(taskPath)
        .writeAsBytes(taskXml.encodeUtf16LeWithBom, flush: true);
    final commandLine = [
      '/Create',
      '/TN',
      appName,
      '/XML',
      "%s",
      '/F',
    ].join(" ");
    return runas(
      'schtasks',
      commandLine.replaceFirst("%s", taskPath),
    );
  }
}

final windows = Platform.isWindows ? Windows() : null;
