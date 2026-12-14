import 'dart:ui';

import 'package:fl_clash/features/meowx/meowx.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('RemoteSubscription and account models', () {
    test('builds downloadUrl for short links, API paths, and fallback', () {
      const shortSub = RemoteSubscription(
        name: 'Short',
        filename: 'a.yaml',
        subscriptionPath: '/x/code123',
      );
      expect(
        shortSub.downloadUrl(
          'https://panel.example.com/',
          subscriptionToken: 'subtok',
        ),
        equals('https://panel.example.com/x/code123'),
      );

      const apiSub = RemoteSubscription(
        name: 'Pkg',
        filename: 'pkg.yaml',
        subscriptionPath: '/api/user/package-subscribe?assignment_id=5',
      );
      expect(
        apiSub.downloadUrl(
          'https://panel.example.com',
          subscriptionToken: 'subtok',
        ),
        equals(
          'https://panel.example.com/api/user/package-subscribe'
          '?assignment_id=5&token=subtok',
        ),
      );

      const hasTokenSub = RemoteSubscription(
        name: 'HasToken',
        filename: 'b.yaml',
        subscriptionPath: '/api/clash/subscribe?filename=b.yaml&token=preset',
      );
      expect(
        hasTokenSub.downloadUrl(
          'https://panel.example.com',
          subscriptionToken: 'subtok',
        ),
        equals(
          'https://panel.example.com/api/clash/subscribe'
          '?filename=b.yaml&token=preset',
        ),
      );

      const legacySub = RemoteSubscription(
        name: 'Legacy',
        filename: 'sub.yaml',
        subscriptionPath: '',
      );
      expect(
        legacySub.downloadUrl(
          'https://panel.example.com',
          subscriptionToken: 'subtok',
        ),
        equals(
          'https://panel.example.com/api/clash/subscribe'
          '?token=subtok&filename=sub.yaml&t=clash',
        ),
      );
    });

    test(
      'parses subscription lists and detects notDownloadedSubscriptions',
      () {
        final list = RemoteSubscription.parseList({
          'subscriptions': [
            {
              'name': 'One',
              'filename': 'one.yaml',
              'subscription_path': '/x/aaa',
              'traffic_used': 1024,
              'traffic_total': '2048',
              'expire_at': '2027-01-01T00:00:00Z',
            },
            {
              'name': 'Two',
              'filename': 'two.yaml',
              'subscription_path':
                  '/api/user/package-subscribe?assignment_id=9',
            },
          ],
        });
        expect(list, hasLength(2));
        expect(list[0].trafficUsed, equals(1024));
        expect(list[0].trafficTotal, equals(2048));
        expect(list[0].expireAt, isNotNull);

        final missing = notDownloadedSubscriptions(
          remote: list,
          host: 'https://panel.example.com',
          localUrls: const ['https://sub.otherdomain.com/x/aaa/'],
        );
        expect(missing.map((s) => s.name), equals(const ['Two']));
      },
    );

    test('parses LoginResult, AccountProfile, avatar URL, and login links', () {
      final ok = LoginSuccess.tryParse({
        'token': 't1',
        'username': 'meow',
        'nickname': '',
        'avatar_url': '/api/user/avatar/9',
      });
      expect(ok, isNotNull);
      expect(ok!.nickname, equals('meow'));
      expect(LoginSuccess.tryParse({'error': 'bad'}), isNull);

      const twoFa = LoginNeeds2FA('tok2fa');
      expect(twoFa.twoFactorToken, equals('tok2fa'));

      final prof = AccountProfile.tryParse({
        'username': 'meow',
        'nickname': 'Cat',
        'avatar_url': '/api/user/avatar/9',
      });
      expect(prof!.nickname, equals('Cat'));
      expect(AccountProfile.tryParse({'error': 'unauthorized'}), isNull);

      expect(
        absoluteAvatarUrl('/api/user/avatar/9', 'https://panel.example.com'),
        equals('https://panel.example.com/api/user/avatar/9'),
      );
      expect(
        absoluteAvatarUrl('https://cdn.example.com/a.png', 'https://p.com'),
        equals('https://cdn.example.com/a.png'),
      );

      final link = parseLoginLink(
        Uri.parse('miaomiaowu://login?host=panel.example.com/&code=abc'),
      );
      expect(link, equals((base: 'https://panel.example.com', code: 'abc')));
      expect(parseLoginLink(Uri.parse('https://example.com')), isNull);
    });
  });

  group('Mesh models and runtime status', () {
    test(
      'parses MeshPanelStatus, MeshDeviceList, and TailscaleRuntimeStatus',
      () {
        final status = MeshPanelStatus.parse({
          'available': true,
          'control_url': 'https://hs.example.com',
          'magic_dns': 'meowx.internal',
          'joined_admin': 'boss',
          'access_scope': 'sites',
          'device_limit': 10,
          'servers': [
            {'name': 'HK-Edge', 'mesh_ip': '100.64.0.2', 'server_id': 3},
          ],
        });
        expect(status.available, isTrue);
        expect(status.joinedAdmin, equals('boss'));
        expect(status.servers.single.meshIp, equals('100.64.0.2'));
        expect(meshAccessScopeText('sites', isZh: true), isNotNull);
        expect(meshAccessScopeText('full', isZh: false), equals('Full mesh'));
        expect(meshDeviceLimitText(0, isZh: true), equals('不限'));
        expect(meshDeviceLimitText(5, isZh: false), equals('5'));

        final devices = MeshDeviceList.parse({
          'devices': [
            {
              'id': 1,
              'name': 'phone',
              'ipv4': '100.64.0.10',
              'online': true,
              'last_seen': '0001-01-01T00:00:00Z',
            },
          ],
          'shared_devices': [
            {
              'id': 2,
              'name': 'router',
              'routes': ['192.168.10.0/24'],
              'online': true,
              'username': 'boss',
            },
          ],
          'sites': [
            {
              'id': 11,
              'original': '192.168.1.0/24',
              'advertised': '10.200.1.0/24',
              'mapped': true,
            },
          ],
        });
        expect(devices.complete, isTrue);
        expect(devices.devices.single.lastSeen, isNull);
        expect(devices.sharedDevices.single.isSiteRouter, isTrue);
        expect(devices.sites.single.advertised, equals('10.200.1.0/24'));

        final envelope = TailscaleRuntimeStatus.parseEnvelope({
          'status': {
            'state': 'Running',
            'self': {
              'id': 1,
              'name': 'phone',
              'addresses': ['100.64.0.10'],
              'online': true,
            },
            'peers': [
              {
                'id': 2,
                'name': 'nas',
                'addresses': ['100.64.0.20'],
                'online': true,
                'active': true,
                'curAddr': '1.2.3.4:41641',
              },
              {
                'id': 3,
                'name': 'box',
                'addresses': ['100.64.0.30'],
                'online': true,
                'active': true,
                'relay': 'tok',
              },
              {
                'id': 4,
                'name': 'idle-node',
                'addresses': ['100.64.0.40'],
                'online': true,
                'active': false,
                'relay': 'hkg',
              },
            ],
          },
        });
        expect(envelope.error, isNull);
        final runtime = envelope.status!;
        expect(runtime.running, isTrue);
        expect(runtime.peerFor(id: 2)!.pathText, equals('直连'));
        expect(
          runtime.peerFor(ip: '100.64.0.30')!.pathText,
          equals('中继 · tok'),
        );
        expect(runtime.peerFor(id: 4)!.pathText, equals('空闲'));
      },
    );

    test('maps MeshApiException actions, backoff, and unauthorized check', () {
      expect(
        meshErrorAction(const MeshApiException(401, 'unauthorized')),
        equals(MeshErrorAction.relogin),
      );
      expect(
        meshErrorAction(const MeshApiException(403, 'forbidden')),
        equals(MeshErrorAction.recheck),
      );
      expect(
        meshErrorAction(const MeshApiException(409, 'conflict')),
        equals(MeshErrorAction.conflict),
      );
      expect(
        meshErrorAction(const MeshApiException(429, 'busy')),
        equals(MeshErrorAction.backoff),
      );
      expect(
        meshErrorAction(const MeshApiException(502, 'bad gateway')),
        equals(MeshErrorAction.unreachable),
      );
      expect(
        meshErrorText(const MeshApiException(409, 'limit'), deviceLimit: 3),
        contains('3 台'),
      );
      expect(meshBackoff(1), equals(const Duration(seconds: 15)));
      expect(meshBackoff(2), equals(const Duration(seconds: 30)));
      expect(meshBackoff(10), equals(const Duration(minutes: 5)));
      expect(isUnauthorizedError(const PanelException('Unauthorized')), isTrue);
      expect(
        isUnauthorizedError(const MeshApiException(401, 'expired')),
        isTrue,
      );
    });
  });

  group('MeowSettings persistence, strings, and entries', () {
    setUp(() async {
      await mockPreferences();
    });

    test(
      'roundtrips MeowSettings JSON and persists via MeowSettingsNotifier',
      () async {
        const settings = MeowSettings(
          account: MeowAccount(
            host: 'https://panel.example.com',
            token: 'tok',
            nickname: 'Cat',
            avatarUrl: '/avatar.png',
          ),
          meshEnabled: true,
          meshControlUrl: 'https://hs.example.com',
          meshMagicDns: 'meowx.internal',
          meshSites: ['192.168.10.0/24'],
          meshCustomHostname: 'my-mac',
          meshAutoHostname: 'macbook',
          meshNodeId: 77,
          stripSubscriptionTailscale: true,
          useMeowxUa: false,
          delayTestMode: DelayTestMode.tcp,
        );
        final restored = MeowSettings.fromJson(settings.toJson());
        expect(restored, equals(settings));
        final invalid = MeowSettings.fromJson(const {'delayTestMode': 'bad'});
        expect(invalid.delayTestMode, equals(DelayTestMode.http));
        expect(restored.account.isLoggedIn, isTrue);
        expect(restored.account.copyWith(token: '').isSessionExpired, isTrue);

        final container = ProviderContainer();
        addTearDown(container.dispose);

        await container.read(meowSettingsProvider.notifier).load();
        await container
            .read(meowSettingsProvider.notifier)
            .update((_) => settings);

        final container2 = ProviderContainer();
        addTearDown(container2.dispose);
        await container2.read(meowSettingsProvider.notifier).load();
        expect(container2.read(meowSettingsProvider), equals(settings));
        expect(container2.read(isMeowLoggedInProvider), isTrue);
        expect(container2.read(isMeowSessionExpiredProvider), isFalse);
        expect(
          container2.read(panelClientProvider)?.base,
          equals('https://panel.example.com'),
        );
      },
    );

    test('resolves Chinese and English strings and exposes UI entry types', () {
      final zh = MeowStrings.fromLocale(const Locale('zh', 'CN'));
      final en = MeowStrings.fromLocale(const Locale('en', 'US'));
      expect(zh.isZh, isTrue);
      expect(en.isZh, isFalse);
      expect(zh.panelTitle, isNot(equals(en.panelTitle)));
      expect(zh.meshTitle, isNot(equals(en.meshTitle)));
      expect(zh.delayTestMode, isNot(equals(en.delayTestMode)));
      expect(zh.delayTestModeTcp, equals('TCP'));
      expect(en.delayTestModeHttp, equals('HTTP'));
      expect(const MeowPanelEntry(), isA<MeowPanelEntry>());
      expect(const MeowMeshEntry(), isA<MeowMeshEntry>());
      expect(const MeowPanelLoginPage(), isA<MeowPanelLoginPage>());
      expect(buildMeowPanelProfileMenuItem, isA<Function>());
    });
  });
}
