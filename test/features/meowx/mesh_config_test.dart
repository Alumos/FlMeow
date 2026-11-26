import 'dart:convert';

import 'package:fl_clash/features/meowx/mesh/mesh_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IPv4 and CIDR operations', () {
    test('parses valid IPv4 addresses and rejects invalid ones', () {
      expect(parseIpv4('0.0.0.0'), equals(0));
      expect(parseIpv4('100.64.0.1'), equals(0x64400001));
      expect(parseIpv4('255.255.255.255'), equals(0xffffffff));
      expect(parseIpv4('256.0.0.1'), isNull);
      expect(parseIpv4('1.2.3'), isNull);
      expect(parseIpv4('1.2.3.4.5'), isNull);
      expect(parseIpv4('1..3.4'), isNull);
      expect(parseIpv4('abc'), isNull);
    });

    test('parses CIDR with host bits masked and checks containment', () {
      final cidr = Ipv4Cidr.parse('192.168.1.42/24')!;
      expect(cidr.toString(), equals('192.168.1.0/24'));
      expect(cidr.contains(parseIpv4('192.168.1.254')!), isTrue);
      expect(cidr.contains(parseIpv4('192.168.2.1')!), isFalse);

      final single = Ipv4Cidr.parse('10.0.0.5')!;
      expect(single.toString(), equals('10.0.0.5/32'));
      expect(Ipv4Cidr.parse('10.0.0.0/8')!.covers(single), isTrue);
      expect(single.overlaps(Ipv4Cidr.parse('10.0.0.0/8')!), isTrue);
      expect(Ipv4Cidr.parse('10.0.0.0/33'), isNull);
      expect(Ipv4Cidr.parse('10.0.0.0/-1'), isNull);
    });

    test('subtracts CIDR hole accurately', () {
      final base = Ipv4Cidr.parse('192.168.0.0/22')!;
      final hole = Ipv4Cidr.parse('192.168.1.0/24')!;
      final remain = subtractCidr(base, hole);
      expect(
        remain.map((c) => c.toString()).toSet(),
        equals({'192.168.0.0/24', '192.168.2.0/23'}),
      );

      expect(subtractCidr(hole, base), isEmpty);
      final disjoint = Ipv4Cidr.parse('10.0.0.0/8')!;
      expect(subtractCidr(base, disjoint), equals([base]));
    });

    test(
      'filters active sites overlapping local IPv4s and builds TUN routes',
      () {
        final sites = meshActiveSites(
          const [
            '192.168.1.0/24',
            '10.10.0.0/16',
            '10.10.0.5/16',
            '0.0.0.0/0',
            'bad',
          ],
          const ['192.168.1.100'],
        );
        expect(sites, equals(const ['10.10.0.0/16']));

        expect(
          meshTunRoutes(
            enabled: false,
            controlUrl: 'https://hs.example.com',
            sites: const ['10.10.0.0/16'],
            localIPv4s: const [],
          ),
          isEmpty,
        );
        expect(
          meshTunRoutes(
            enabled: true,
            controlUrl: 'https://hs.example.com',
            sites: const ['100.64.0.0/10', '10.10.0.0/16'],
            localIPv4s: const [],
          ),
          equals(const ['100.64.0.0/10', '10.10.0.0/16']),
        );
      },
    );

    test('adjusts TUN routeAddress and routeExcludeAddress', () {
      final adjusted = meshAdjustRoutes(
        const ['1.0.0.0/8'],
        const ['100.64.0.0/10', '192.168.0.0/16', 'fc00::/7'],
        const ['100.64.0.0/10', '192.168.1.0/24'],
      );
      expect(
        adjusted.routeAddress,
        containsAll(const ['1.0.0.0/8', '100.64.0.0/10', '192.168.1.0/24']),
      );
      expect(adjusted.routeExclude, contains('fc00::/7'));
      expect(adjusted.routeExclude, isNot(contains('100.64.0.0/10')));
      final parsedExcludes = adjusted.routeExclude
          .map(Ipv4Cidr.parse)
          .nonNulls
          .toList();
      final excludedHole = parseIpv4('192.168.1.50')!;
      final keptLan = parseIpv4('192.168.2.50')!;
      expect(parsedExcludes.any((c) => c.contains(excludedHole)), isFalse);
      expect(parsedExcludes.any((c) => c.contains(keptLan)), isTrue);
    });

    test('narrows wildcard proxy bypass list around mesh routes', () {
      final narrowed = meshNarrowBypass(
        const ['localhost', '192.168.*', '10.*'],
        const ['192.168.1.0/24'],
      );
      expect(narrowed, contains('localhost'));
      expect(narrowed, contains('10.*'));
      expect(narrowed, isNot(contains('192.168.*')));
      expect(narrowed, contains('192.168.0.*'));
      expect(narrowed, contains('192.168.2*'));
      expect(narrowed, isNot(contains('192.168.1.*')));
    });
  });

  group('Hostname and state file helpers', () {
    test('normalizes hostnames and validates custom hostnames', () {
      expect(meshHostname('My_MacBook Pro!'), equals('my-macbook-pro'));
      expect(meshHostname('---'), equals('meowx'));
      expect(meshHostname('a' * 80).length, equals(63));

      final empty = parseMeshCustomHostname('   ');
      expect(empty.name, isEmpty);
      expect(empty.error, isNull);

      final invalid = parseMeshCustomHostname('中文设备');
      expect(invalid.error, isNotNull);

      final valid = parseMeshCustomHostname('Home-NAS_01');
      expect(valid.name, equals('home-nas-01'));
      expect(valid.error, isNull);

      expect(
        meshEffectiveHostname(custom: 'nas', auto: 'macbook'),
        equals('nas'),
      );
      expect(
        meshEffectiveHostname(custom: '', auto: 'macbook'),
        equals('macbook'),
      );
      expect(meshDnsName('nas', ''), equals('nas.$meshDefaultMagicDns'));
      expect(meshDnsName('nas', 'tail.net'), equals('nas.tail.net'));
    });

    test('reads NodeID from tsnet tailscaled.state JSON', () {
      final profilesJson = json.encode({
        '1a2b': {'ID': '1a2b', 'Key': 'profile-1a2b', 'NodeID': '42'},
      });
      final content = json.encode({
        '_current-profile': base64.encode(utf8.encode('profile-1a2b')),
        '_profiles': base64.encode(utf8.encode(profilesJson)),
      });
      expect(meshNodeIdFromState(content), equals(42));
      expect(meshNodeIdFromState('not-json'), isNull);
      expect(meshNodeIdFromState('{}'), isNull);
    });
  });

  group('applyMeowNetworking', () {
    test(
      'injects mesh node, priority-rules, DNS policy, fake-ip-filter, and TUN carving',
      () {
        final rawConfig = <String, dynamic>{
          'proxies': [
            {'name': 'HK-1', 'type': 'ss'},
            {'name': 'OldTS', 'type': 'tailscale'},
            {'name': meshOutboundName, 'type': 'tailscale'},
          ],
          'proxy-groups': [
            {
              'name': 'OnlyTS',
              'type': 'select',
              'proxies': ['OldTS'],
            },
            {
              'name': 'Mixed',
              'type': 'select',
              'proxies': ['HK-1', 'OldTS'],
            },
          ],
          'dns': {
            'enhanced-mode': 'fake-ip',
            'nameserver': ['https://1.1.1.1/dns-query', 'ts://OldTS'],
            'nameserver-policy': {
              '+.corp.local': 'ts://OldTS',
              '+.keep.local': ['8.8.8.8', 'tailscale://OldTS'],
            },
            'fake-ip-filter': ['*.lan'],
          },
          'tun': Map<String, dynamic>.unmodifiable({
            'enable': true,
            'route-exclude-address': ['100.64.0.0/10', '192.168.0.0/16'],
          }),
          'sub-rules': {
            'corp': ['DOMAIN-SUFFIX,corp.local,OldTS'],
          },
        };
        final rules = <dynamic>[
          'IP-CIDR,100.64.0.0/10,OldTS,no-resolve',
          'AND,((DOMAIN,a.com),(NETWORK,tcp)),OldTS',
          'SUB-RULE,(DOMAIN,b.com),corp',
          'MATCH,HK-1',
        ];
        const injection = MeshInjection(
          controlUrl: 'https://hs.example.com',
          hostname: 'macbook',
          magicDns: 'meowx.internal',
          sites: ['192.168.50.0/24'],
          authKey: 'tskey-auth-xyz',
        );

        final patch = applyMeowNetworking(
          rawConfig,
          rules,
          stripTailscale: false,
          mesh: injection,
        );

        expect(
          patch.subscriptionTailscaleNodes,
          containsAll(const ['OldTS', meshOutboundName]),
        );
        expect(
          patch.rules[0],
          equals('IP-CIDR,100.64.0.0/10,DIRECT,no-resolve'),
        );
        expect(
          patch.rules[1],
          equals('AND,((DOMAIN,a.com),(NETWORK,tcp)),DIRECT'),
        );
        expect(patch.rules[2], equals('SUB-RULE,(DOMAIN,b.com),corp'));
        expect(patch.rules[3], equals('MATCH,HK-1'));

        final proxies = (rawConfig['proxies'] as List).cast<Map>();
        expect(proxies.where((p) => p['name'] == 'OldTS'), isEmpty);
        final meshNode = proxies.singleWhere(
          (p) => p['name'] == meshOutboundName,
        );
        expect(meshNode['type'], equals('tailscale'));
        expect(meshNode['control-url'], equals('https://hs.example.com'));
        expect(meshNode['state-dir'], equals(meshStateDir));
        expect(meshNode['auth-key'], equals('tskey-auth-xyz'));

        expect(
          rawConfig['priority-rules'],
          equals([
            'IP-CIDR,$meshDeviceCidr,$meshOutboundName,no-resolve',
            'DOMAIN-SUFFIX,meowx.internal,$meshOutboundName',
            'IP-CIDR,192.168.50.0/24,$meshOutboundName,no-resolve',
          ]),
        );

        final groups = (rawConfig['proxy-groups'] as List).cast<Map>();
        expect(groups[0]['proxies'], equals(['DIRECT']));
        expect(groups[1]['proxies'], equals(['HK-1']));

        final dns = rawConfig['dns'] as Map;
        expect(dns['nameserver'], equals(['https://1.1.1.1/dns-query']));
        final policy = dns['nameserver-policy'] as Map;
        expect(policy.containsKey('+.corp.local'), isFalse);
        expect(policy['+.keep.local'], equals(['8.8.8.8']));
        expect(policy['+.meowx.internal'], equals('ts://$meshOutboundName'));
        expect(dns['fake-ip-filter'], contains('+.meowx.internal'));

        final tun = rawConfig['tun'] as Map;
        expect(tun['route-exclude-address'], isNot(contains('100.64.0.0/10')));

        final subRules = rawConfig['sub-rules'] as Map;
        expect(subRules['corp'], equals(['DOMAIN-SUFFIX,corp.local,DIRECT']));
      },
    );

    test(
      'MeshInjection fingerprint and equality reflect configuration changes',
      () {
        const a = MeshInjection(
          controlUrl: 'https://hs.example.com',
          hostname: 'h1',
          magicDns: 'm.internal',
          sites: ['10.0.0.0/24'],
        );
        const b = MeshInjection(
          controlUrl: 'https://hs.example.com',
          hostname: 'h1',
          magicDns: 'm.internal',
          sites: ['10.0.0.0/24'],
        );
        const c = MeshInjection(
          controlUrl: 'https://hs.example.com',
          hostname: 'h1',
          magicDns: 'm.internal',
          sites: ['10.0.0.0/24'],
          authKey: 'k1',
        );
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a, isNot(equals(c)));
        expect(a.node().containsKey('auth-key'), isFalse);
        expect(c.node()['auth-key'], equals('k1'));
      },
    );
  });
}
