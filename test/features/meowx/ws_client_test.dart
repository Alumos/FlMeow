import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:fl_clash/features/meowx/panel/client.dart';
import 'package:fl_clash/features/meowx/panel/crypto.dart';
import 'package:fl_clash/features/meowx/panel/ws_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'PanelWsClient handshakes, authenticates, and deduplicates revs',
    () async {
      final masterKeyPair = await MeowCrypto.newEphemeral();
      final masterPub = Uint8List.fromList(
        (await masterKeyPair.extractPublicKey()).bytes,
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final authCompleter = Completer<Map<String, dynamic>>();
      final serverSub = server.listen((request) async {
        if (request.uri.path != '/api/secure/ws') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        final socket = await WebSocketTransformer.upgrade(request);
        SecretKey? c2s;
        SecretKey? s2c;
        var step = 0;
        await for (final event in socket) {
          final bytes = (event as List<int>);
          if (step == 0) {
            final clientPub = bytes.sublist(0, 32);
            final shared = await X25519().sharedSecretKey(
              keyPair: masterKeyPair,
              remotePublicKey: SimplePublicKey(
                clientPub,
                type: KeyPairType.x25519,
              ),
            );
            final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
            final salt = [...clientPub, ...masterPub];
            c2s = await hkdf.deriveKey(
              secretKey: shared,
              nonce: salt,
              info: utf8.encode(MeowCrypto.wsC2S),
            );
            s2c = await hkdf.deriveKey(
              secretKey: shared,
              nonce: salt,
              info: utf8.encode(MeowCrypto.wsS2C),
            );
            step = 1;
          } else if (step == 1) {
            final opened = await MeowCrypto.openWsFrame(
              bytes,
              key: c2s!,
              expectedCounter: 0,
            );
            authCompleter.complete(
              (json.decode(utf8.decode(opened.plain)) as Map)
                  .cast<String, dynamic>(),
            );
            for (var i = 0; i < 3; i++) {
              final rev = i == 2 ? 'rev-2' : 'rev-1';
              final msg = utf8.encode(
                json.encode({'type': 'subscription_changed', 'rev': rev}),
              );
              socket.add(
                await MeowCrypto.sealWsFrame(msg, key: s2c!, counter: i),
              );
            }
            step = 2;
          }
        }
      });

      final cache = MemoryCertCache();
      await cache.write(
        '127.0.0.1',
        masterPub,
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
      );
      final panel = PanelClient(
        'http://127.0.0.1:${server.port}',
        cache: cache,
      );

      final revs = <String>[];
      final secondRev = Completer<void>();
      final ws = PanelWsClient(
        client: panel,
        token: 'session-token-1',
        onSubscriptionChanged: (rev) {
          revs.add(rev);
          if (revs.length == 2 && !secondRev.isCompleted) {
            secondRev.complete();
          }
        },
        onSessionExpired: () => fail('unexpected session expiration'),
        keepaliveInterval: const Duration(minutes: 5),
      );

      ws.start();
      try {
        final auth = await authCompleter.future.timeout(
          const Duration(seconds: 5),
        );
        expect(auth['token'], 'session-token-1');
        await secondRev.future.timeout(const Duration(seconds: 5));
        expect(revs, ['rev-1', 'rev-2']);
      } finally {
        ws.dispose();
        await serverSub.cancel();
        await server.close(force: true);
      }
    },
  );
}
