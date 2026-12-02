import 'package:flclashx/common/windows_network_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses the persistent command only when requested', () async {
    final calls = <String>[];
    final guard = WindowsNetworkGuard(call: (request) async {
      calls.add(request['command'] as String);
      return '';
    });
    await guard.arm();
    await guard.arm(persistent: true);
    await guard.release();
    expect(calls, ['guard_arm', 'guard_arm_persistent', 'guard_release']);
  });

  test('returns connected only after attaching the TUN exception', () async {
    final calls = <String>[];
    final guard = WindowsNetworkGuard(call: (request) async {
      calls.add(request['command'] as String);
      return '';
    });
    await guard.arm();
    final started = await guard.startProtected(
      startListeners: () async {
        calls.add('start listeners');
        return true;
      },
      stopListeners: () async => calls.add('stop listeners'),
    );
    expect(started, isTrue);
    expect(calls, ['guard_arm', 'start listeners', 'guard_attach']);
  });

  test('failed attachment stops the listener and keeps filters armed',
      () async {
    final calls = <String>[];
    final guard = WindowsNetworkGuard(call: (request) async {
      final command = request['command'] as String;
      calls.add(command);
      return command == 'guard_attach' ? 'Adapter is unavailable' : '';
    });
    await guard.arm();
    await expectLater(
      guard.startProtected(
        startListeners: () async => true,
        stopListeners: () async => calls.add('stop listeners'),
      ),
      throwsStateError,
    );
    expect(calls, ['guard_arm', 'guard_attach', 'stop listeners']);
  });

  test('unavailable helper is a failure, not an arm acknowledgment', () async {
    final guard = WindowsNetworkGuard(call: (_) async => null);
    await expectLater(guard.arm(), throwsStateError);
  });
}
