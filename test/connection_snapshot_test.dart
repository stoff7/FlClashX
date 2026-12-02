import 'package:flclashx/models/common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('connection snapshot keeps route and executable details', () {
    final path = r'C:\Games\Example\Game.exe';
    final metadata = <String, dynamic>{
      'uid': 0,
      'network': 'udp',
      'sourceIP': '10.0.0.2',
      'sourcePort': '42000',
      'destinationIP': '192.0.2.1',
      'destinationPort': '443',
      'host': '',
      'process': 'Game.exe',
      'remoteDestination': '192.0.2.1',
    };
    final snapshot = <String, dynamic>{
      'id': 'example',
      'start': '2026-12-02T18:00:00Z',
      'metadata': {...metadata, 'processPath': path},
      'chains': ['Node A', 'Games', 'VPN'],
      'rule': 'ProcessPath',
      'rulePayload': path,
    };

    final connection = Connection.fromJson(snapshot);
    expect(connection.metadata.processPath, path);
    expect(connection.rule, 'ProcessPath');
    expect(connection.rulePayload, path);
    expect(connection.chains.reversed, ['VPN', 'Games', 'Node A']);

    final legacy = Connection.fromJson({
      ...snapshot,
      'metadata': metadata,
      'rule': null,
      'rulePayload': null,
    });
    expect(legacy.metadata.processPath, isEmpty);
    expect(legacy.rule, isEmpty);
    expect(legacy.rulePayload, isEmpty);
  });
}
