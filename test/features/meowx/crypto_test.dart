import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:fl_clash/features/meowx/panel/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MeowCrypto cert verification', () {
    late SimpleKeyPair rootKeyPair;
    late List<int> rootPubBytes;
    late SimpleKeyPair masterKeyPair;
    late Uint8List masterPubBytes;

    setUp(() async {
      rootKeyPair = await Ed25519().newKeyPair();
      rootPubBytes = (await rootKeyPair.extractPublicKey()).bytes;
      masterKeyPair = await MeowCrypto.newEphemeral();
      masterPubBytes = Uint8List.fromList(
        (await masterKeyPair.extractPublicKey()).bytes,
      );
    });

    Future<Map<String, dynamic>> signCert({
      String? masterPubB64,
      String domain = 'panel.example.com',
      Object expireUnix = 2000000000,
      SimpleKeyPair? signer,
    }) async {
      final pubB64 = masterPubB64 ?? base64.encode(masterPubBytes);
      final msg = utf8.encode('mmx-cert-v1\n$pubB64\n$domain\n$expireUnix');
      final sig = await Ed25519().sign(msg, keyPair: signer ?? rootKeyPair);
      return {
        'masterPub': pubB64,
        'domain': domain,
        'expireUnix': expireUnix,
        'sig': base64.encode(sig.bytes),
      };
    }

    test(
      'verifies a valid certificate and matches domain case-insensitively',
      () async {
        final cert = await signCert(domain: 'Panel.Example.COM');
        final verified = await MeowCrypto.verifyCert(
          cert,
          host: 'panel.example.com',
          rootPub: rootPubBytes,
          nowUnix: 1700000000,
        );
        expect(verified, equals(masterPubBytes));

        final offThread = await MeowCrypto.verifyCertOffThread(
          cert,
          host: 'panel.example.com',
          rootPub: rootPubBytes,
          nowUnix: 1700000000,
        );
        expect(offThread, equals(masterPubBytes));
      },
    );

    test('accepts string expireUnix', () async {
      final cert = await signCert(expireUnix: '2000000000');
      final verified = await MeowCrypto.verifyCert(
        cert,
        host: 'panel.example.com',
        rootPub: rootPubBytes,
        nowUnix: 1700000000,
      );
      expect(verified, equals(masterPubBytes));
    });

    test('rejects expired certificate', () async {
      final cert = await signCert(expireUnix: 1700000000);
      await expectLater(
        () => MeowCrypto.verifyCert(
          cert,
          host: 'panel.example.com',
          rootPub: rootPubBytes,
          nowUnix: 1700000000,
        ),
        throwsA(isA<CertException>()),
      );
    });

    test('rejects domain mismatch', () async {
      final cert = await signCert(domain: 'other.example.com');
      await expectLater(
        () => MeowCrypto.verifyCert(
          cert,
          host: 'panel.example.com',
          rootPub: rootPubBytes,
          nowUnix: 1700000000,
        ),
        throwsA(isA<CertException>()),
      );
    });

    test('rejects wrong signer or tampered signature', () async {
      final otherRoot = await Ed25519().newKeyPair();
      final wrongSigned = await signCert(signer: otherRoot);
      await expectLater(
        () => MeowCrypto.verifyCert(
          wrongSigned,
          host: 'panel.example.com',
          rootPub: rootPubBytes,
          nowUnix: 1700000000,
        ),
        throwsA(isA<CertException>()),
      );

      final cert = await signCert();
      final sigBytes = base64.decode(cert['sig'] as String);
      sigBytes[0] ^= 0xff;
      cert['sig'] = base64.encode(sigBytes);
      await expectLater(
        () => MeowCrypto.verifyCert(
          cert,
          host: 'panel.example.com',
          rootPub: rootPubBytes,
          nowUnix: 1700000000,
        ),
        throwsA(isA<CertException>()),
      );
    });

    test('rejects missing fields and invalid masterPub length', () async {
      await expectLater(
        () => MeowCrypto.verifyCert(
          const {'domain': 'panel.example.com'},
          host: 'panel.example.com',
          rootPub: rootPubBytes,
          nowUnix: 1700000000,
        ),
        throwsA(isA<CertException>()),
      );

      final shortPub = await signCert(
        masterPubB64: base64.encode(Uint8List(16)),
      );
      await expectLater(
        () => MeowCrypto.verifyCert(
          shortPub,
          host: 'panel.example.com',
          rootPub: rootPubBytes,
          nowUnix: 1700000000,
        ),
        throwsA(isA<CertException>()),
      );
    });
  });

  group('MeowCrypto RPC seal/open', () {
    late SimpleKeyPair serverKeyPair;
    late List<int> serverPub;

    setUp(() async {
      serverKeyPair = await MeowCrypto.newEphemeral();
      serverPub = (await serverKeyPair.extractPublicKey()).bytes;
    });

    test(
      'roundtrips RPC request and response with X25519 + HKDF + AEAD',
      () async {
        final ephemeral = await MeowCrypto.ephemeralFromSeed(
          List<int>.generate(32, (i) => i + 1),
        );
        final keys = await MeowCrypto.rpcKeys(
          ephemeral: ephemeral,
          masterPub: serverPub,
        );
        final singleC2S = await MeowCrypto.deriveKey(
          ephemeral: ephemeral,
          masterPub: serverPub,
          info: MeowCrypto.rpcC2S,
        );
        expect(
          await keys.c2s.extractBytes(),
          equals(await singleC2S.extractBytes()),
        );

        final requestPlain = utf8.encode('{"path":"/login","method":"POST"}');
        final envelope = await MeowCrypto.sealRpcRequest(
          ephemeral: ephemeral,
          masterPub: serverPub,
          plain: requestPlain,
          key: keys.c2s,
        );
        expect(envelope.length, equals(32 + 12 + requestPlain.length + 16));

        final clientPub = envelope.sublist(0, 32);
        final cipherBody = envelope.sublist(32);

        final shared = await X25519().sharedSecretKey(
          keyPair: serverKeyPair,
          remotePublicKey: SimplePublicKey(clientPub, type: KeyPairType.x25519),
        );
        final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
        final salt = [...clientPub, ...serverPub];
        final serverC2S = await hkdf.deriveKey(
          secretKey: shared,
          nonce: salt,
          info: utf8.encode(MeowCrypto.rpcC2S),
        );
        final serverS2C = await hkdf.deriveKey(
          secretKey: shared,
          nonce: salt,
          info: utf8.encode(MeowCrypto.rpcS2C),
        );

        final decryptedReq = await MeowCrypto.open(cipherBody, key: serverC2S);
        expect(decryptedReq, equals(requestPlain));

        final responsePlain = utf8.encode(
          '{"token":"tok_123","username":"cat"}',
        );
        final responseBody = await MeowCrypto.seal(
          responsePlain,
          key: serverS2C,
          nonce: MeowCrypto.randomBytes(12),
        );
        final decryptedRes = await MeowCrypto.openRpcResponse(
          ephemeral: ephemeral,
          masterPub: serverPub,
          body: responseBody,
          key: keys.s2c,
        );
        expect(decryptedRes, equals(responsePlain));
      },
    );

    test('fails when response ciphertext is tampered', () async {
      final ephemeral = await MeowCrypto.newEphemeral();
      final keys = await MeowCrypto.rpcKeys(
        ephemeral: ephemeral,
        masterPub: serverPub,
      );
      final sealed = await MeowCrypto.seal(
        utf8.encode('{"ok":true}'),
        key: keys.s2c,
        nonce: MeowCrypto.randomBytes(12),
      );
      sealed[sealed.length - 1] ^= 0x01;
      await expectLater(
        () => MeowCrypto.openRpcResponse(
          ephemeral: ephemeral,
          masterPub: serverPub,
          body: sealed,
          key: keys.s2c,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });

  group('MeowCrypto WS frames', () {
    test('encodes counter nonce and roundtrips frames in order', () async {
      final serverKeyPair = await MeowCrypto.newEphemeral();
      final serverPub = (await serverKeyPair.extractPublicKey()).bytes;
      final ephemeral = await MeowCrypto.newEphemeral();
      final keys = await MeowCrypto.wsKeys(
        ephemeral: ephemeral,
        masterPub: serverPub,
      );

      final nonce = MeowCrypto.wsCounterNonce(0x0102030405);
      expect(nonce.sublist(0, 4), equals([0, 0, 0, 0]));
      expect(nonce.sublist(4), equals([0, 0, 0, 1, 2, 3, 4, 5]));

      final plain = utf8.encode('{"type":"subscription_changed","rev":"r1"}');
      final frame = await MeowCrypto.sealWsFrame(
        plain,
        key: keys.c2s,
        counter: 7,
      );
      expect(frame.length, equals(8 + plain.length + 16));

      final opened = await MeowCrypto.openWsFrame(
        frame,
        key: keys.c2s,
        expectedCounter: 7,
      );
      expect(opened.counter, equals(7));
      expect(opened.plain, equals(plain));

      await expectLater(
        () => MeowCrypto.openWsFrame(frame, key: keys.c2s, expectedCounter: 8),
        throwsFormatException,
      );

      frame[frame.length - 1] ^= 0xff;
      await expectLater(
        () => MeowCrypto.openWsFrame(frame, key: keys.c2s),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });
}
