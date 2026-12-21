import 'package:flclashx/common/rule_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('infers rule types from domains, URLs, IPs, processes and raw rules', () {
    const input = '''
# comment
example.com
https://sub.example.org/some/path?q=1
*.cdn.net
1.1.1.1
10.0.0.0/8
2001:db8::1
discord.exe
DOMAIN-KEYWORD,mybank,REJECT
''';
    final rules = RuleParser.parseLines(input, target: 'DIRECT');
    expect(rules.map((r) => r.value).toList(), [
      'DOMAIN-SUFFIX,example.com,DIRECT',
      'DOMAIN-SUFFIX,sub.example.org,DIRECT',
      'DOMAIN-SUFFIX,cdn.net,DIRECT',
      'IP-CIDR,1.1.1.1/32,DIRECT,no-resolve',
      'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR6,2001:db8::1/128,DIRECT,no-resolve',
      'PROCESS-NAME,discord.exe,DIRECT',
      'DOMAIN-KEYWORD,mybank,REJECT',
    ]);
  });

  test('supports exactDomain mode', () {
    final rules = RuleParser.parseLines(
      'api.example.com',
      target: 'PROXY',
      exactDomain: true,
    );
    expect(rules.single.value, 'DOMAIN,api.example.com,PROXY');
  });
}
