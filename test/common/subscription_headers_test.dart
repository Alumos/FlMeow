import 'dart:convert';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/subscription_headers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('subscription headers and UA', () {
    test('builds MeowX subscription UA with mihomo and MeowX prefix', () {
      final ua = meowxSubscriptionUa(platform: 'macOS');
      expect(ua, equals('mihomo/1.19.0 MeowX/$meowxCompatVersion (macOS)'));
    });

    test('parses plain and base64 profile-title headers', () {
      expect(subscriptionTitle(null), isNull);
      expect(subscriptionTitle('   '), isNull);
      expect(subscriptionTitle('  My Airport  '), equals('My Airport'));

      final encoded = base64.encode(utf8.encode('妙妙屋订阅'));
      expect(subscriptionTitle('base64:$encoded'), equals('妙妙屋订阅'));
      final unpadded = encoded.replaceAll('=', '');
      expect(subscriptionTitle('BASE64: $unpadded'), equals('妙妙屋订阅'));
      expect(subscriptionTitle('base64:%%%invalid%%%'), isNull);
    });

    test('parses profile-update-interval hours with fallback', () {
      expect(
        subscriptionUpdateInterval('12'),
        equals(const Duration(hours: 12)),
      );
      expect(
        subscriptionUpdateInterval('0'),
        equals(const Duration(hours: 24)),
      );
      expect(
        subscriptionUpdateInterval('-3', defaultHours: 6),
        equals(const Duration(hours: 6)),
      );
      expect(
        subscriptionUpdateInterval('abc'),
        equals(const Duration(hours: 24)),
      );
      expect(
        subscriptionUpdateInterval(null),
        equals(const Duration(hours: 24)),
      );
    });
  });

  group('isShareLinkSubscription and fetchClashSubscription', () {
    test('detects plain and base64 share-link subscriptions vs Clash YAML', () {
      const plainLinks =
          'vmess://eyJhZGQiOiIxLjIuMy40In0=\nvless://uuid@host:443\ntrojan://pw@host:443';
      expect(isShareLinkSubscription(utf8.encode(plainLinks)), isTrue);

      final b64Links = base64.encode(utf8.encode(plainLinks));
      expect(isShareLinkSubscription(utf8.encode(b64Links)), isTrue);

      final urlSafe = base64Url
          .encode(utf8.encode('ss://abc@1.2.3.4:8388\nhy2://pw@1.2.3.4:443'))
          .replaceAll('=', '');
      expect(isShareLinkSubscription(utf8.encode(urlSafe)), isTrue);

      const clashYaml = 'port: 7890\nproxies:\n  - name: HK\n    type: ss\n';
      expect(isShareLinkSubscription(utf8.encode(clashYaml)), isFalse);
      expect(isShareLinkSubscription(const []), isFalse);
    });

    test('returns first response when Clash YAML is returned', () async {
      final calls = <String?>[];
      final res = await fetchClashSubscription<String>((ua) async {
        calls.add(ua);
        return 'proxies:\n  - name: a\n';
      }, utf8.encode);
      expect(calls, equals([null]));
      expect(res, contains('proxies:'));
    });

    test(
      'retries with clash.meta UA when first response is share links',
      () async {
        final calls = <String?>[];
        final res = await fetchClashSubscription<String>((ua) async {
          calls.add(ua);
          if (ua == null) {
            return 'vmess://aaa\nvless://bbb\n';
          }
          return 'proxies:\n  - name: ok\n';
        }, utf8.encode);
        expect(calls, equals([null, clashCompatUa]));
        expect(res, contains('proxies:'));
      },
    );

    test(
      'throws MessageException when both responses are share links',
      () async {
        await expectLater(
          () => fetchClashSubscription<String>(
            (_) async => 'vmess://aaa\nss://bbb\n',
            utf8.encode,
          ),
          throwsA(
            isA<MessageException>().having(
              (e) => e.message,
              'message',
              equals(currentAppLocalizations.subscriptionIsShareLinks),
            ),
          ),
        );
      },
    );
  });
}
