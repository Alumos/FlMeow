import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/features/meowx/panel/client.dart';
import 'package:fl_clash/features/meowx/panel/crypto.dart';
import 'package:fl_clash/features/meowx/panel/models.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _RpcResponder =
    ({int status, Object body}) Function(Map<String, dynamic> inner);

class _MockPanelAdapter implements HttpClientAdapter {
  _MockPanelAdapter({
    required this.certJson,
    required this.masterKeyPair,
    required this.onRpc,
  });

  final Map<String, dynamic> certJson;
  final SimpleKeyPair masterKeyPair;
  final _RpcResponder onRpc;
  final List<Map<String, dynamic>> receivedInner = [];
  bool corruptNextResponse = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/api/secure/cert')) {
      return ResponseBody.fromString(
        json.encode(certJson),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    if (options.path.endsWith('/api/secure/rpc')) {
      final chunks = <int>[];
      if (requestStream != null) {
        await for (final chunk in requestStream) {
          chunks.addAll(chunk);
        }
      }
      final ePub = chunks.sublist(0, 32);
      final cipherBody = chunks.sublist(32);
      final masterPub = (await masterKeyPair.extractPublicKey()).bytes;
      final shared = await X25519().sharedSecretKey(
        keyPair: masterKeyPair,
        remotePublicKey: SimplePublicKey(ePub, type: KeyPairType.x25519),
      );
      final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
      final salt = [...ePub, ...masterPub];
      final c2s = await hkdf.deriveKey(
        secretKey: shared,
        nonce: salt,
        info: utf8.encode(MeowCrypto.rpcC2S),
      );
      final s2c = await hkdf.deriveKey(
        secretKey: shared,
        nonce: salt,
        info: utf8.encode(MeowCrypto.rpcS2C),
      );
      final plainBytes = await MeowCrypto.open(cipherBody, key: c2s);
      final inner = (json.decode(utf8.decode(plainBytes)) as Map)
          .cast<String, dynamic>();
      receivedInner.add(inner);

      final reply = onRpc(inner);
      final sealed = await MeowCrypto.seal(
        utf8.encode(json.encode(reply.body)),
        key: s2c,
        nonce: MeowCrypto.randomBytes(12),
      );
      if (corruptNextResponse) {
        corruptNextResponse = false;
        sealed[sealed.length - 1] ^= 0xff;
      }
      return ResponseBody.fromBytes(
        sealed,
        reply.status,
        headers: {
          Headers.contentTypeHeader: ['application/octet-stream'],
        },
      );
    }
    return ResponseBody.fromString('not found', 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('PanelClient encrypted RPC & helpers', () {
    late SimpleKeyPair rootKeyPair;
    late List<int> rootPub;
    late SimpleKeyPair masterKeyPair;
    late Map<String, dynamic> certJson;
    late MemoryCertCache cache;

    setUp(() async {
      rootKeyPair = await Ed25519().newKeyPair();
      rootPub = (await rootKeyPair.extractPublicKey()).bytes;
      masterKeyPair = await MeowCrypto.newEphemeral();
      final masterPubB64 = base64.encode(
        (await masterKeyPair.extractPublicKey()).bytes,
      );
      const domain = 'panel.example.com';
      final expire = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 86400;
      final sig = await Ed25519().sign(
        utf8.encode('mmx-cert-v1\n$masterPubB64\n$domain\n$expire'),
        keyPair: rootKeyPair,
      );
      certJson = {
        'masterPub': masterPubB64,
        'domain': domain,
        'expireUnix': expire,
        'sig': base64.encode(sig.bytes),
      };
      cache = MemoryCertCache();
    });

    PanelClient createClient(
      _RpcResponder onRpc, {
      void Function(_MockPanelAdapter adapter)? onAdapter,
    }) {
      final adapter = _MockPanelAdapter(
        certJson: certJson,
        masterKeyPair: masterKeyPair,
        onRpc: onRpc,
      );
      onAdapter?.call(adapter);
      final dio = Dio()..httpClientAdapter = adapter;
      return PanelClient(
        'panel.example.com/',
        dio: dio,
        cache: cache,
        rootPub: rootPub,
      );
    }

    test('normalizes base URL and parses DoH answers', () {
      expect(
        PanelClient.normalizeBase('  panel.example.com/// '),
        equals('https://panel.example.com'),
      );
      expect(
        PanelClient.normalizeBase('http://127.0.0.1:8080/'),
        equals('http://127.0.0.1:8080'),
      );
      expect(
        PanelClient.parseDohAnswer({
          'Answer': [
            {'type': 5, 'data': 'cname.example.com'},
            {'type': 1, 'data': '203.0.113.10'},
          ],
        }),
        equals('203.0.113.10'),
      );
      expect(PanelClient.parseDohAnswer({'Answer': const []}), isNull);
    });

    test(
      'performs login, 2FA, subscriptions, GET /user/token, and profile',
      () async {
        late _MockPanelAdapter adapter;
        final client = createClient((inner) {
          switch (inner['path']) {
            case '/login':
              if (inner['username'] == 'twofa') {
                return (
                  status: 200,
                  body: {'requires_2fa': true, 'two_factor_token': 'tf_99'},
                );
              }
              return (
                status: 200,
                body: {
                  'token': 'session_tok',
                  'username': 'alice',
                  'nickname': 'Alice',
                  'avatar_url': '/api/user/avatar/1',
                },
              );
            case '/login/2fa':
              return (
                status: 200,
                body: {'token': 'session_2fa', 'username': 'twofa'},
              );
            case '/user/token':
              return (status: 200, body: {'token': 'sub_tok_abc'});
            case '/subscriptions':
              return (
                status: 200,
                body: {
                  'subscriptions': [
                    {
                      'name': 'Main',
                      'filename': 'main.yaml',
                      'subscription_path': '/x/short1',
                    },
                  ],
                },
              );
            case '/user/profile':
              return (
                status: 200,
                body: {
                  'username': 'alice',
                  'nickname': 'Alice Updated',
                  'avatar_url': '/api/user/avatar/2',
                },
              );
            default:
              return (status: 404, body: {'error': 'unknown'});
          }
        }, onAdapter: (a) => adapter = a);

        final ok = await client.login(username: 'alice', password: 'pw');
        expect(ok, isA<LoginSuccess>());
        expect((ok as LoginSuccess).token, equals('session_tok'));

        final twoFa = await client.login(username: 'twofa', password: 'pw');
        expect(twoFa, isA<LoginNeeds2FA>());
        expect((twoFa as LoginNeeds2FA).twoFactorToken, equals('tf_99'));

        final verified = await client.login2fa(
          twoFactorToken: 'tf_99',
          code: '123456',
        );
        expect((verified as LoginSuccess).token, equals('session_2fa'));

        final subToken = await client.subscriptionToken('session_tok');
        expect(subToken, equals('sub_tok_abc'));
        final tokenReq = adapter.receivedInner.last;
        expect(tokenReq['path'], equals('/user/token'));
        expect(tokenReq['method'], equals('GET'));

        final subs = await client.subscriptions('session_tok');
        expect(subs, hasLength(1));
        expect(subs.first.name, equals('Main'));

        final prof = await client.profile('session_tok');
        expect(prof.nickname, equals('Alice Updated'));
      },
    );

    test(
      'performs mesh endpoints and preserves HTTP error status codes',
      () async {
        final client = createClient((inner) {
          switch (inner['path']) {
            case '/user/mesh/status':
              return (
                status: 200,
                body: {
                  'available': true,
                  'control_url': 'https://hs.example.com',
                  'magic_dns': 'meowx.internal',
                  'device_limit': 5,
                },
              );
            case '/user/mesh/enroll':
              return (
                status: 200,
                body: {
                  'auth_key': 'tskey-auth-123',
                  'control_url': 'https://hs.example.com',
                  'magic_dns': 'meowx.internal',
                  'sites': [
                    {'id': 1, 'original': '192.168.10.0/24'},
                  ],
                },
              );
            case '/user/mesh/devices':
              return (
                status: 200,
                body: {
                  'devices': [
                    {
                      'id': 7,
                      'name': 'laptop',
                      'ipv4': '100.64.0.7',
                      'online': true,
                    },
                  ],
                  'sites': const [],
                },
              );
            case '/user/mesh/devices/7':
              return (status: 200, body: {'success': true});
            default:
              return (status: 409, body: {'error': 'device limit reached'});
          }
        });

        final status = await client.meshStatus('tok');
        expect(status.available, isTrue);
        expect(status.controlUrl, equals('https://hs.example.com'));

        final enroll = await client.meshEnroll(
          'tok',
          hostname: 'laptop',
          os: 'macOS',
          version: '0.5.5',
        );
        expect(enroll.authKey, equals('tskey-auth-123'));
        expect(enroll.sites.single.advertised, equals('192.168.10.0/24'));

        final devices = await client.meshDevices('tok');
        expect(devices.devices.single.ipv4, equals('100.64.0.7'));

        await client.meshDeleteDevice('tok', 7);

        await expectLater(
          () => client.meshDeleteDevice('tok', 99),
          throwsA(
            isA<MeshApiException>().having((e) => e.status, 'status', 409),
          ),
        );
      },
    );

    test('clears cert cache when RPC decryption fails', () async {
      late _MockPanelAdapter adapter;
      final client = createClient(
        (_) => (status: 200, body: {'ok': true}),
        onAdapter: (a) => adapter = a,
      );
      await client.masterPub();
      expect(await cache.read('panel.example.com'), isNotNull);

      adapter.corruptNextResponse = true;
      await expectLater(
        () => client.rpc('/ping', method: 'GET'),
        throwsA(isA<PanelException>()),
      );
      expect(await cache.read('panel.example.com'), isNull);
    });

    test('formats certErrorReason for known codes and legacy errors', () {
      expect(certErrorReason({'code': 'no_domain'}), contains('对外域名'));
      expect(certErrorReason({'code': 'no_license'}), contains('许可证'));
      expect(certErrorReason({'code': 'domain_claimed'}), contains('另一份许可证'));
      expect(
        certErrorReason({
          'code': 'backoff',
          'retry_after': 30,
          'cause': 'no_license',
        }),
        contains('30 秒'),
      );
      expect(
        certErrorReason({'code': 'backoff', 'error': '证书签发中'}),
        contains('正在签发'),
      );
      expect(
        certErrorReason({'code': 'issuer_error', 'error': 'timeout'}),
        contains('timeout'),
      );
      expect(
        certErrorReason({'error': 'license is not configured'}),
        contains('许可证'),
      );
      expect(certErrorReason('<html>502</html>'), isEmpty);
    });
  });
}
