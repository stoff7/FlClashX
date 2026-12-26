import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'constant.dart';
import 'print.dart';

const _pipeName = r'\\.\pipe\FlClashX.Helper.v4';
const _maxMessage = 4096;

Future<String?> callWindowsHelper(Map<String, Object> message) async {
  if (!Platform.isWindows) return null;
  final payload = utf8.encode(jsonEncode(message));
  if (payload.isEmpty || payload.length > _maxMessage) return null;
  try {
    final (response, errorReason) = await Isolate.run(() => _callPipe(payload));
    if (errorReason != null) {
      commonPrint.log('windows helper pipe: $errorReason');
    }
    return response;
  } catch (e) {
    commonPrint.log('windows helper pipe exception: $e');
    return null;
  }
}

Future<bool> windowsHelperDefinitelyStopped() async {
  if (!Platform.isWindows) return true;
  try {
    return await Isolate.run(() {
      final arena = Arena();
      try {
        return _servicePid(arena) == 0;
      } finally {
        arena.releaseAll();
      }
    });
  } catch (_) {
    return false;
  }
}

// A zero result means SCM confirmed the service is absent or stopped.
// Null means the state could not be determined or is transitioning.
int? _servicePid(Arena arena) {
  final manager = OpenSCManager(nullptr, nullptr, SC_MANAGER_CONNECT);
  if (manager == 0) return null;
  try {
    final service = OpenService(
      manager,
      appHelperService.toNativeUtf16(allocator: arena),
      SERVICE_QUERY_STATUS,
    );
    if (service == 0)
      return GetLastError() == ERROR_SERVICE_DOES_NOT_EXIST ? 0 : null;
    try {
      final status = arena<SERVICE_STATUS_PROCESS>();
      final result = QueryServiceStatusEx(
        service,
        SC_STATUS_PROCESS_INFO,
        status.cast(),
        sizeOf<SERVICE_STATUS_PROCESS>(),
        arena<Uint32>(),
      );
      if (result == 0) return null;
      return switch (status.ref.dwCurrentState) {
        SERVICE_RUNNING =>
          status.ref.dwProcessId == 0 ? null : status.ref.dwProcessId,
        SERVICE_STOPPED => 0,
        _ => null,
      };
    } finally {
      CloseServiceHandle(service);
    }
  } finally {
    CloseServiceHandle(manager);
  }
}

Future<(String?, String?)> _callPipe(Uint8List payload) async {
  final arena = Arena();
  try {
    final pid = _servicePid(arena);
    if (pid == null || pid == 0) return (null, null);
    final path = _pipeName.toNativeUtf16(allocator: arena);
    final timer = Stopwatch()..start();
    int pipe;
    while (true) {
      pipe = CreateFile(
        path,
        GENERIC_READ | FILE_WRITE_DATA,
        0,
        nullptr,
        OPEN_EXISTING,
        SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION,
        0,
      );
      if (pipe != INVALID_HANDLE_VALUE) break;
      final error = GetLastError();
      if ((error != ERROR_PIPE_BUSY && error != ERROR_FILE_NOT_FOUND) ||
          timer.elapsed >= const Duration(seconds: 1)) {
        return (null, 'CreateFile failed (error=$error, pid=$pid)');
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    try {
      final serverPid = arena<Uint32>();
      final getServerPid = DynamicLibrary.open('kernel32.dll').lookupFunction<
          Int32 Function(IntPtr, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)>('GetNamedPipeServerProcessId');
      if (getServerPid(pipe, serverPid) == 0 || serverPid.value != pid) {
        return (
          null,
          'GetNamedPipeServerProcessId mismatch (expected=$pid, got=${serverPid.value})',
        );
      }

      final buffer = arena<Uint8>(_maxMessage + 4);
      final bytes = buffer.asTypedList(_maxMessage + 4);
      final view = ByteData.sublistView(bytes);
      view.setUint32(0, payload.length, Endian.little);
      bytes.setRange(4, 4 + payload.length, payload);
      final count = arena<Uint32>();
      if (WriteFile(pipe, buffer, payload.length + 4, count, nullptr) == 0 ||
          count.value != payload.length + 4) {
        return (
          null,
          'WriteFile failed (error=${GetLastError()}, written=${count.value})',
        );
      }

      final available = arena<Uint32>();
      Future<String?> read(int length) async {
        if (length == 0) return null;
        while (timer.elapsed < const Duration(seconds: 6)) {
          if (PeekNamedPipe(pipe, nullptr, 0, nullptr, available, nullptr) ==
              0) {
            return 'PeekNamedPipe failed (error=${GetLastError()})';
          }
          if (available.value >= length) {
            if (ReadFile(pipe, buffer, length, count, nullptr) != 0 &&
                count.value == length) {
              return null;
            }
            return 'ReadFile failed (error=${GetLastError()}, read=${count.value}, expected=$length)';
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        return 'read timeout (expected=$length bytes)';
      }

      final headerErr = await read(4);
      if (headerErr != null) return (null, headerErr);
      final size = view.getUint32(0, Endian.little);
      if (size > _maxMessage) return (null, 'invalid response size=$size');
      final bodyErr = await read(size);
      if (bodyErr != null) return (null, bodyErr);
      final response = utf8.decode(bytes.sublist(0, size));
      // Leave the connection alive until the response has been read.
      buffer.value = 1;
      WriteFile(pipe, buffer, 1, count, nullptr);
      return (response, null);
    } finally {
      CloseHandle(pipe);
    }
  } finally {
    arena.releaseAll();
  }
}
