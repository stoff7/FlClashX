import 'windows_helper_pipe.dart';

const windowsGuardTunDevice = 'FlClashX Guard';
const windowsGuardPreferenceKey = 'windowsNetworkGuard';
const windowsGuardPersistentPreferenceKey = 'windowsNetworkGuardPersistent';

class WindowsNetworkGuard {
  const WindowsNetworkGuard({this.call = callWindowsHelper});

  final Future<String?> Function(Map<String, Object>) call;

  Future<void> arm({bool persistent = false}) =>
      _command(persistent ? 'guard_arm_persistent' : 'guard_arm');

  Future<void> attach() => _command('guard_attach');

  Future<bool> startProtected({
    required Future<bool> Function() startListeners,
    required Future<void> Function() stopListeners,
  }) async {
    if (!await startListeners()) return false;
    try {
      await attach();
      return true;
    } catch (_) {
      // Keep WFP armed so the user can retry or release it explicitly.
      await stopListeners();
      rethrow;
    }
  }

  Future<void> release() => _command('guard_release');

  Future<void> _command(String command) async {
    final response = await call({'command': command});
    if (response == null) {
      throw StateError('FlClashX Windows helper is unavailable');
    }
    if (response.isNotEmpty) throw StateError(response);
  }
}
