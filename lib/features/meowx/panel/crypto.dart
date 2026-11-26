import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class MeowCrypto {
  MeowCrypto._();

  static const trustRootB64 = '/cKXW8AIOPE6ChoZtXjP8N+KkIYvKLvnpLyaLPrpTQM=';

  static const rpcC2S = 'mmx-secure-rpc-c2s-v1';
  static const rpcS2C = 'mmx-secure-rpc-s2c-v1';
  static const wsC2S = 'mmx-secure-ws-c2s-v1';
  static const wsS2C = 'mmx-secure-ws-s2c-v1';

  static final _x25519 = X25519();
  static final _aead = Chacha20.poly1305Aead();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final _rng = Random.secure();

  static Uint8List randomBytes(int n) =>
      Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));

  static Future<SimpleKeyPair> newEphemeral() => _x25519.newKeyPair();

  static Future<SimpleKeyPair> ephemeralFromSeed(List<int> seed) =>
      _x25519.newKeyPairFromSeed(seed);

  static Future<SecretKey> deriveKey({
    required SimpleKeyPair ephemeral,
    required List<int> masterPub,
    required String info,
  }) async {
    final keys = await deriveKeys(
      ephemeral: ephemeral,
      masterPub: masterPub,
      infos: [info],
    );
    return keys.single;
  }

  static Future<List<SecretKey>> deriveKeys({
    required SimpleKeyPair ephemeral,
    required List<int> masterPub,
    required List<String> infos,
  }) async {
    final ePub = (await ephemeral.extractPublicKey()).bytes;
    final shared = await _x25519.sharedSecretKey(
      keyPair: ephemeral,
      remotePublicKey: SimplePublicKey(masterPub, type: KeyPairType.x25519),
    );
    final salt = [...ePub, ...masterPub];
    return [
      for (final info in infos)
        await _hkdf.deriveKey(
          secretKey: shared,
          nonce: salt,
          info: utf8.encode(info),
        ),
    ];
  }

  static Future<({SecretKey c2s, SecretKey s2c})> rpcKeys({
    required SimpleKeyPair ephemeral,
    required List<int> masterPub,
  }) async {
    final keys = await deriveKeys(
      ephemeral: ephemeral,
      masterPub: masterPub,
      infos: const [rpcC2S, rpcS2C],
    );
    return (c2s: keys[0], s2c: keys[1]);
  }

  static Future<Uint8List> seal(
    List<int> plain, {
    required SecretKey key,
    required List<int> nonce,
  }) async {
    final box = await _aead.encrypt(plain, secretKey: key, nonce: nonce);
    return Uint8List.fromList(box.concatenation());
  }

  static Future<Uint8List> open(
    List<int> combined, {
    required SecretKey key,
  }) async {
    final box = SecretBox.fromConcatenation(
      combined,
      nonceLength: 12,
      macLength: 16,
    );
    return Uint8List.fromList(await _aead.decrypt(box, secretKey: key));
  }

  static Future<Uint8List> sealRpcRequest({
    required SimpleKeyPair ephemeral,
    required List<int> masterPub,
    required List<int> plain,
    List<int>? nonce,
    SecretKey? key,
  }) async {
    key ??= await deriveKey(
      ephemeral: ephemeral,
      masterPub: masterPub,
      info: rpcC2S,
    );
    final ePub = (await ephemeral.extractPublicKey()).bytes;
    final body = await seal(plain, key: key, nonce: nonce ?? randomBytes(12));
    return Uint8List.fromList([...ePub, ...body]);
  }

  static Future<Uint8List> openRpcResponse({
    required SimpleKeyPair ephemeral,
    required List<int> masterPub,
    required List<int> body,
    SecretKey? key,
  }) async {
    key ??= await deriveKey(
      ephemeral: ephemeral,
      masterPub: masterPub,
      info: rpcS2C,
    );
    return open(body, key: key);
  }

  static Future<Uint8List> verifyCert(
    Map<String, dynamic> json, {
    required String host,
    List<int>? rootPub,
    int? nowUnix,
  }) async {
    final masterPubB64 = json['masterPub']?.toString() ?? '';
    final domain = json['domain']?.toString() ?? '';
    final expire = switch (json['expireUnix']) {
      int v => v,
      num v => v.toInt(),
      String v => int.tryParse(v) ?? 0,
      _ => 0,
    };
    final sigB64 = json['sig']?.toString() ?? '';
    if (masterPubB64.isEmpty || domain.isEmpty || sigB64.isEmpty) {
      throw const CertException('主控证书格式不合法');
    }
    final now = nowUnix ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (expire <= now) {
      throw const CertException('主控证书已过期');
    }
    if (domain.toLowerCase() != host.toLowerCase()) {
      throw CertException('主控证书域名不匹配：$domain ≠ $host');
    }
    final List<int> masterPub;
    final List<int> sigBytes;
    try {
      masterPub = base64.decode(masterPubB64);
      sigBytes = base64.decode(sigB64);
    } on FormatException {
      throw const CertException('主控证书编码不合法');
    }
    if (masterPub.length != 32) {
      throw const CertException('主控公钥长度不合法');
    }
    final msg = utf8.encode('mmx-cert-v1\n$masterPubB64\n$domain\n$expire');
    final ok = await Ed25519().verify(
      msg,
      signature: Signature(
        sigBytes,
        publicKey: SimplePublicKey(
          rootPub ?? base64.decode(trustRootB64),
          type: KeyPairType.ed25519,
        ),
      ),
    );
    if (!ok) {
      throw const CertException('主控证书签名无效');
    }
    return Uint8List.fromList(masterPub);
  }

  static Future<Uint8List> verifyCertOffThread(
    Map<String, dynamic> json, {
    required String host,
    List<int>? rootPub,
    int? nowUnix,
  }) {
    final cert = <String, dynamic>{
      for (final key in const ['masterPub', 'domain', 'expireUnix', 'sig'])
        key: json[key],
    };
    return Isolate.run(
      () => verifyCert(cert, host: host, rootPub: rootPub, nowUnix: nowUnix),
    );
  }
}

class CertException implements Exception {
  const CertException(this.message);

  final String message;

  @override
  String toString() => message;
}
