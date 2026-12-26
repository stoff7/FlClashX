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

  group('filterValidOverrideRules', () {
    final baseConfig = <String, dynamic>{
      'proxies': [
        {'name': 'CustomNode', 'type': 'socks5', 'server': '1.2.3.4', 'port': 1080},
      ],
      'proxy-groups': [
        {'name': 'VPN', 'type': 'select', 'proxies': ['CustomNode']},
      ],
    };

    test('keeps built-in targets, existing groups, and enabled proxies', () {
      final skipped = <(String, String)>[];
      final result = filterValidOverrideRules(
        [
          'DOMAIN-SUFFIX,ru,DIRECT',
          'DOMAIN,ads.example,REJECT',
          'DOMAIN,drop.example,REJECT-DROP',
          'DOMAIN,pass.example,PASS',
          'DOMAIN,compat.example,COMPATIBLE',
          'DOMAIN,global.example,GLOBAL',
          'DOMAIN-SUFFIX,youtube.com,VPN',
          'PROCESS-NAME,discord.exe,CustomNode',
        ],
        baseConfig,
        onSkipped: (rule, target) => skipped.add((rule, target)),
      );

      expect(result, hasLength(8));
      expect(skipped, isEmpty);
    });

    test('drops rules targeting missing groups or disabled/deleted proxies', () {
      final skipped = <(String, String)>[];
      final result = filterValidOverrideRules(
        [
          'DOMAIN-SUFFIX,example.com,PROXY',
          'PROCESS-NAME,app.exe,DeletedProxy',
          'DOMAIN-SUFFIX,ok.com,VPN',
          '   ',
        ],
        baseConfig,
        onSkipped: (rule, target) => skipped.add((rule, target)),
      );

      expect(result, ['DOMAIN-SUFFIX,ok.com,VPN']);
      expect(skipped, [
        ('DOMAIN-SUFFIX,example.com,PROXY', 'PROXY'),
        ('PROCESS-NAME,app.exe,DeletedProxy', 'DeletedProxy'),
      ]);
    });

    test('parses options, MATCH, SUB-RULE, and logical rules', () {
      final skipped = <(String, String)>[];
      final result = filterValidOverrideRules(
        [
          'IP-CIDR,1.1.1.1/32,VPN,no-resolve',
          'IP-CIDR,2.2.2.2/32,MissingGroup,src,no-resolve',
          'MATCH,VPN',
          'MATCH,MissingFinal',
          'SUB-RULE,(NETWORK,tcp),my-sub-rule',
          'AND,((NETWORK,UDP),(DST-PORT,443)),REJECT-DROP',
          'OR,((DOMAIN,a.com),(DOMAIN,b.com)),MissingLogical,no-resolve',
          'NOT,((DOMAIN,c.com)),CustomNode',
        ],
        baseConfig,
        onSkipped: (rule, target) => skipped.add((rule, target)),
      );

      expect(result, [
        'IP-CIDR,1.1.1.1/32,VPN,no-resolve',
        'MATCH,VPN',
        'SUB-RULE,(NETWORK,tcp),my-sub-rule',
        'AND,((NETWORK,UDP),(DST-PORT,443)),REJECT-DROP',
        'NOT,((DOMAIN,c.com)),CustomNode',
      ]);
      expect(skipped, [
        ('IP-CIDR,2.2.2.2/32,MissingGroup,src,no-resolve', 'MissingGroup'),
        ('MATCH,MissingFinal', 'MissingFinal'),
        ('OR,((DOMAIN,a.com),(DOMAIN,b.com)),MissingLogical,no-resolve', 'MissingLogical'),
      ]);
    });
  });
}
