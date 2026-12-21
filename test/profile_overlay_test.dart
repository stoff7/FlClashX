import 'package:flclashx/common/profile_overlay.dart';
import 'package:flclashx/models/profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  CustomProxy makeProxy(
    String id,
    String name, {
    bool enabled = true,
    List<String> groups = const [],
  }) =>
      CustomProxy(
        id: id,
        name: name,
        enabled: enabled,
        groups: groups,
        config: {
          'name': name,
          'type': 'socks5',
          'server': '127.0.0.1',
          'port': 1080,
        },
      );

  test('auto-injects enabled proxies into first visible select group and GLOBAL', () {
    final raw = <String, dynamic>{
      'proxies': [
        {'name': 'SubNode', 'type': 'vless', 'server': 'a', 'port': 443},
      ],
      'proxy-groups': [
        {'name': 'Hidden', 'type': 'url-test', 'hidden': true, 'proxies': ['SubNode']},
        {'name': 'VPN', 'type': 'select', 'proxies': ['SubNode']},
        {'name': 'YouTube', 'type': 'select', 'proxies': ['VPN']},
        {'name': 'GLOBAL', 'type': 'select', 'proxies': ['VPN']},
      ],
    };

    final override = OverrideData(
      enable: true,
      proxies: [
        makeProxy('1', 'MySocks'),
        makeProxy('2', 'DisabledSocks', enabled: false),
      ],
    );

    applyCustomProxiesOverlay(raw, override);

    final proxyNames = (raw['proxies'] as List).map((e) => e['name']).toList();
    expect(proxyNames, contains('MySocks'));
    expect(proxyNames, isNot(contains('DisabledSocks')));

    final groups = {
      for (final g in raw['proxy-groups'] as List) g['name']: g['proxies'],
    };
    expect(groups['VPN'].first, 'MySocks');
    expect(groups['GLOBAL'].first, 'MySocks');
    expect(groups['YouTube'], isNot(contains('MySocks')));
    expect(groups['Hidden'], isNot(contains('MySocks')));
  });

  test('respects explicit group targets and replaces duplicate proxy names', () {
    final raw = <String, dynamic>{
      'proxies': [
        {'name': 'MySocks', 'type': 'http', 'server': 'old', 'port': 80},
      ],
      'proxy-groups': [
        {'name': 'VPN', 'type': 'select', 'proxies': ['MySocks']},
        {'name': 'YouTube', 'type': 'select', 'proxies': ['VPN']},
      ],
    };

    final override = OverrideData(
      enable: true,
      proxies: [makeProxy('1', 'MySocks', groups: ['YouTube'])],
    );

    applyCustomProxiesOverlay(raw, override);

    final proxies = raw['proxies'] as List;
    expect(proxies, hasLength(1));
    expect(proxies.single['type'], 'socks5');

    final groups = {
      for (final g in raw['proxy-groups'] as List) g['name']: g['proxies'],
    };
    expect(groups['YouTube'].first, 'MySocks');
  });

  test('no-op when override disabled or script active', () {
    final raw = <String, dynamic>{
      'proxies': [],
      'proxy-groups': [
        {'name': 'VPN', 'type': 'select', 'proxies': []},
      ],
    };
    final override = OverrideData(
      enable: true,
      proxies: [makeProxy('1', 'MySocks')],
    );

    applyCustomProxiesOverlay(raw, override, scriptActive: true);
    expect(raw['proxies'], isEmpty);

    applyCustomProxiesOverlay(raw, override.copyWith(enable: false));
    expect(raw['proxies'], isEmpty);
  });
}
