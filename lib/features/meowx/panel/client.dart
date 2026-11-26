import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/common/print.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/subscription_headers.dart';
import 'crypto.dart';
import 'models.dart';

class PanelClient {
  PanelClient(
    String base, {
    Dio? dio,
    CertCache? cache,
    List<int>? rootPub,
  }) : base = normalizeBase(base),
       _dio = dio ?? _directDio(),
       _cache = cache ?? const PrefsCertCache(),
       _rootPub = rootPub;

  static String userAgent = 'MeowX/$meowxCompatVersion (${_platformLabel()})';

  final String base;
  final Dio _dio;
  final CertCache _cache;
  final List<int>? _rootPub;
  Uint8List? _masterPub;
  String? _pinnedIp;

  String get host => Uri.parse(base).host;

  static String _platformLabel() {
    if (Platform.isAndroid) {
      return 'Android';
    }
    if (Platform.isWindows) {
      return 'Windows';
    }
    if (Platform.isMacOS) {
      return 'macOS';
    }
    if (Platform.isLinux) {
      return 'Linux';
    }
    return Platform.operatingSystem;
  }

  static String normalizeBase(String raw) {
    var value = raw.trim();
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static Dio _directDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.findProxy = (_) => 'DIRECT';
        client.badCertificateCallback = null;
        return client;
      },
    );
    return dio;
  }

  static const _dohEndpoints = [
    'https://1.1.1.1/dns-query',
    'https://223.5.5.5/resolve',
  ];

  static bool _isConnectStage(DioException error) =>
      error.type == DioExceptionType.connectionError ||
      error.type == DioExceptionType.connectionTimeout;

  static String? parseDohAnswer(dynamic body) {
    final answers = body is Map ? body['Answer'] : null;
    if (answers is! List) {
      return null;
    }
    for (final answer in answers) {
      if (answer is! Map || answer['type'] != 1) {
        continue;
      }
      final ip = answer['data']?.toString().trim() ?? '';
      if (ip.isNotEmpty && InternetAddress.tryParse(ip) != null) {
        return ip;
      }
    }
    return null;
  }

  Future<String?> _dohLookup(String name) async {
    final dio = _directDio();
    try {
      for (final endpoint in _dohEndpoints) {
        try {
          final res = await dio.get<dynamic>(
            endpoint,
            queryParameters: {'name': name, 'type': 'A'},
            options: Options(
              responseType: ResponseType.json,
              receiveTimeout: const Duration(seconds: 8),
              headers: {
                'accept': 'application/dns-json',
                HttpHeaders.userAgentHeader: userAgent,
              },
            ),
          );
          final ip = parseDohAnswer(res.data);
          if (ip != null) {
            commonPrint.log('MeowX panel: $name resolved via $endpoint -> $ip');
            return ip;
          }
        } catch (error) {
          commonPrint.log('MeowX panel: DoH $endpoint failed: $error');
        }
      }
      return null;
    } finally {
      dio.close();
    }
  }

  Dio _pinnedDio(String ip) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.findProxy = (_) => 'DIRECT';
        client.badCertificateCallback = null;
        client.connectionFactory = (uri, _, _) {
          final port = uri.hasPort && uri.port != 0
              ? uri.port
              : (uri.scheme == 'https' ? 443 : 80);
          final raw = Socket.connect(
            ip,
            port,
            timeout: const Duration(seconds: 15),
          );
          final socket = uri.scheme == 'https'
              ? raw.then<Socket>((s) => SecureSocket.secure(s, host: uri.host))
              : raw;
          return Future.value(ConnectionTask.fromSocket(socket, () {}));
        };
        return client;
      },
    );
    return dio;
  }

  Future<T> _send<T>(Future<T> Function(Dio dio) send) async {
    final pinned = _pinnedIp;
    Dio? pinnedClient;
    try {
      if (pinned != null) {
        pinnedClient = _pinnedDio(pinned);
        return await send(pinnedClient);
      }
      return await send(_dio);
    } on DioException catch (error) {
      if (!_isConnectStage(error)) {
        rethrow;
      }
      _pinnedIp = null;
      if (InternetAddress.tryParse(host) != null) {
        rethrow;
      }
      final ip = await _dohLookup(host);
      if (ip == null) {
        rethrow;
      }
      final retryClient = _pinnedDio(ip);
      try {
        final result = await send(retryClient);
        _pinnedIp = ip;
        return result;
      } finally {
        retryClient.close();
      }
    } finally {
      pinnedClient?.close();
    }
  }

  Future<Uint8List> masterPub({bool refresh = false}) async {
    if (_masterPub != null && !refresh) {
      return _masterPub!;
    }
    final cached = refresh ? null : await _cache.read(host);
    if (cached != null) {
      _masterPub = cached;
      unawaited(
        _fetchCert().then(
          (pub) {
            _masterPub = pub;
          },
          onError: (Object error) {
            commonPrint.log('MeowX cert refresh failed: $error');
          },
        ),
      );
      return cached;
    }
    return _masterPub = await _fetchCert();
  }

  Future<Uint8List> _fetchCert() async {
    final Response<dynamic> res;
    try {
      res = await _send(
        (dio) => dio.get<dynamic>(
          '$base/api/secure/cert',
          options: Options(
            responseType: ResponseType.json,
            receiveTimeout: const Duration(seconds: 15),
            headers: {HttpHeaders.userAgentHeader: userAgent},
            validateStatus: (_) => true,
          ),
        ),
      );
    } on DioException catch (error) {
      throw PanelException('无法连接主控：${error.message ?? error.type.name}');
    }
    if (res.statusCode != 200 || res.data is! Map) {
      final reason = res.statusCode != 200 && res.data is! Map
          ? '应答不是来自主控（多半是主控前面的 CDN / 反向代理），请确认主控地址与反代设置'
          : certErrorReason(res.data);
      throw PanelException(
        '无法获取主控证书（HTTP ${res.statusCode}）${reason.isEmpty ? '' : '：$reason'}',
      );
    }
    final jsonMap = (res.data as Map).cast<String, dynamic>();
    final pub = await MeowCrypto.verifyCertOffThread(
      jsonMap,
      host: host,
      rootPub: _rootPub,
    );
    final expire = switch (jsonMap['expireUnix']) {
      int v => v,
      num v => v.toInt(),
      String v => int.tryParse(v) ?? 0,
      _ => 0,
    };
    await _cache.write(host, pub, expire);
    return pub;
  }

  Future<Map<String, dynamic>> rpc(
    String path, {
    String method = 'POST',
    Map<String, dynamic> payload = const {},
    String? token,
  }) async {
    final result = await rpcWithStatus(
      path,
      method: method,
      payload: payload,
      token: token,
    );
    return result.body;
  }

  Future<({int status, Map<String, dynamic> body})> rpcWithStatus(
    String path, {
    String method = 'POST',
    Map<String, dynamic> payload = const {},
    String? token,
  }) async {
    final pub = await masterPub();
    final inner = <String, dynamic>{
      ...payload,
      'path': path,
      'method': method,
      if (token != null && token.isNotEmpty) 'token': token,
      'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'nonce': _uuid(),
    };
    final ephemeral = await MeowCrypto.newEphemeral();
    final keys = await MeowCrypto.rpcKeys(ephemeral: ephemeral, masterPub: pub);
    final envelope = await MeowCrypto.sealRpcRequest(
      ephemeral: ephemeral,
      masterPub: pub,
      plain: utf8.encode(json.encode(inner)),
      key: keys.c2s,
    );
    final Response<List<int>> res;
    try {
      res = await _send(
        (dio) => dio.post<List<int>>(
          '$base/api/secure/rpc',
          data: Stream.fromIterable([envelope]),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/octet-stream',
              Headers.contentLengthHeader: envelope.length,
              HttpHeaders.userAgentHeader: userAgent,
            },
            responseType: ResponseType.bytes,
            receiveTimeout: const Duration(seconds: 20),
            validateStatus: (_) => true,
          ),
        ),
      );
    } on DioException catch (error) {
      throw PanelException('无法连接主控：${error.message ?? error.type.name}');
    }
    final body = res.data ?? const [];
    if (body.length < 12 + 16) {
      throw PanelException('主控响应异常（HTTP ${res.statusCode}）');
    }
    final Uint8List plain;
    try {
      plain = await MeowCrypto.openRpcResponse(
        ephemeral: ephemeral,
        masterPub: pub,
        body: body,
        key: keys.s2c,
      );
    } catch (_) {
      await _cache.clear(host);
      _masterPub = null;
      throw const PanelException('主控响应无法解密，请重试');
    }
    final decoded = json.decode(utf8.decode(plain));
    final status = res.statusCode ?? 200;
    if (decoded is Map) {
      return (status: status, body: decoded.cast<String, dynamic>());
    }
    return (status: status, body: <String, dynamic>{'data': decoded});
  }

  static String _uuid() {
    final bytes = MeowCrypto.randomBytes(16);
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static String? _error(Map<String, dynamic> body) {
    if (body['success'] == false ||
        body['error'] != null ||
        body['message'] != null &&
            body['token'] == null &&
            body['requires_2fa'] != true) {
      return (body['error'] ?? body['message'] ?? '请求失败').toString();
    }
    return null;
  }

  Future<LoginResult> login({
    required String username,
    required String password,
  }) async {
    final res = await rpc(
      '/login',
      payload: {
        'username': username,
        'password': password,
        'remember_me': true,
        'turnstile_token': '',
      },
    );
    return _loginResult(res);
  }

  Future<LoginResult> login2fa({
    required String twoFactorToken,
    required String code,
  }) async {
    final res = await rpc(
      '/login/2fa',
      payload: {'two_factor_token': twoFactorToken, 'code': code},
    );
    return _loginResult(res);
  }

  Future<LoginResult> loginRecovery({
    required String twoFactorToken,
    required String recoveryCode,
  }) async {
    final res = await rpc(
      '/login/recovery',
      payload: {
        'two_factor_token': twoFactorToken,
        'recovery_code': recoveryCode,
      },
    );
    return _loginResult(res);
  }

  Future<LoginResult> loginQr(String code) async {
    final res = await rpc('/login/qr', payload: {'code': code});
    return _loginResult(res);
  }

  LoginResult _loginResult(Map<String, dynamic> body) {
    if (body['requires_2fa'] == true) {
      return LoginNeeds2FA(body['two_factor_token']?.toString() ?? '');
    }
    final ok = LoginSuccess.tryParse(body);
    if (ok != null) {
      return ok;
    }
    throw PanelException(_error(body) ?? '登录失败');
  }

  Future<String> subscriptionToken(String token) async {
    final res = await rpc('/user/token', method: 'GET', token: token);
    final value = res['token']?.toString();
    if (value == null || value.isEmpty) {
      throw PanelException(_error(res) ?? '未拿到订阅令牌');
    }
    return value;
  }

  Future<List<RemoteSubscription>> subscriptions(String token) async {
    final res = await rpc('/subscriptions', method: 'GET', token: token);
    final err = _error(res);
    if (err != null &&
        res['subscriptions'] == null &&
        res['items'] == null &&
        res['data'] == null) {
      throw PanelException(err);
    }
    final payload =
        res.containsKey('data') && res['data'] is List && res.length == 1
        ? res['data']
        : res;
    return RemoteSubscription.parseList(payload);
  }

  Future<AccountProfile> profile(String token) async {
    final res = await rpc('/user/profile', method: 'GET', token: token);
    final account = AccountProfile.tryParse(res);
    if (account == null) {
      throw PanelException(_error(res) ?? '未拿到个人资料');
    }
    return account;
  }

  Future<Map<String, dynamic>> _meshRpc(
    String path, {
    String method = 'POST',
    Map<String, dynamic> payload = const {},
    required String token,
  }) async {
    final res = await rpcWithStatus(
      path,
      method: method,
      payload: payload,
      token: token,
    );
    if (res.status >= 400) {
      final msg = (res.body['error'] ?? res.body['message'])?.toString() ?? '';
      throw MeshApiException(
        res.status,
        msg.isEmpty ? '主控回 HTTP ${res.status}' : msg,
      );
    }
    return res.body;
  }

  Future<MeshPanelStatus> meshStatus(String token) async {
    final body = await _meshRpc(
      '/user/mesh/status',
      method: 'GET',
      token: token,
    );
    return MeshPanelStatus.parse(body);
  }

  Future<MeshDeviceList> meshDevices(String token) async {
    final body = await _meshRpc(
      '/user/mesh/devices',
      method: 'GET',
      token: token,
    );
    return MeshDeviceList.parse(body);
  }

  Future<MeshEnrollment> meshEnroll(
    String token, {
    required String hostname,
    required String os,
    required String version,
    int? previousNodeId,
  }) async {
    final body = await _meshRpc(
      '/user/mesh/enroll',
      token: token,
      payload: {
        'hostname': hostname,
        'os': os,
        'client': 'meowx',
        'version': version,
        'previous_node_id': ?previousNodeId,
      },
    );
    return MeshEnrollment.parse(body);
  }

  Future<void> meshDeleteDevice(String token, int id) async {
    final body = await _meshRpc(
      '/user/mesh/devices/$id',
      method: 'DELETE',
      token: token,
    );
    final err = body['error']?.toString() ?? '';
    if (err.isNotEmpty) {
      throw PanelException(err);
    }
  }
}

String certErrorReason(Object? data) {
  if (data is! Map) {
    return '';
  }
  final raw = (data['error']?.toString() ?? '').trim();
  final code = (data['code']?.toString() ?? '').trim();
  if (raw.isEmpty && code.isEmpty) {
    return '';
  }
  final retryAfter = switch (data['retry_after']) {
    num v => v.toInt(),
    String v => int.tryParse(v.trim()) ?? 0,
    _ => 0,
  };
  return _describeCertError(
    code,
    raw,
    cause: (data['cause']?.toString() ?? '').trim(),
    retryAfter: retryAfter,
  );
}

const _certStatusHint = '管理员可在面板「系统设置 → 主控地址 → 客户端证书状态」查看';

String _describeCertError(
  String code,
  String raw, {
  String cause = '',
  int retryAfter = 0,
}) {
  final legacy = code.isEmpty;
  if (code == 'no_domain' || (legacy && raw.contains('未配置对外域名'))) {
    return '主控还没填对外域名，请管理员在面板「系统设置 → 主控地址」填好后重试';
  }
  if (code == 'no_license' ||
      (legacy && raw.contains('license is not configured'))) {
    return '主控尚未激活许可证，无法登录客户端';
  }
  if (code == 'domain_claimed' ||
      (legacy && raw.contains('claimed by another license'))) {
    return '主控地址的域名已绑定在另一份许可证名下';
  }
  if (code == 'backoff') {
    if (retryAfter <= 0 || (cause.isEmpty && raw.contains('签发中'))) {
      return '主控正在签发证书，请稍后重试';
    }
    final wait = '上次签发证书失败，约 $retryAfter 秒后自动重试';
    if (cause.isNotEmpty && cause != 'backoff') {
      return '$wait；${_describeCertError(cause, raw)}';
    }
    return raw.isEmpty ? wait : '$wait；原因：$raw（$_certStatusHint）';
  }
  if (code == 'issuer_error') {
    return '主控向许可证服务申请证书失败：${raw.isEmpty ? '未知错误' : raw}（$_certStatusHint）';
  }
  return raw;
}

abstract class CertCache {
  const CertCache();

  Future<Uint8List?> read(String host);

  Future<void> write(String host, Uint8List pub, int expireUnix);

  Future<void> clear(String host);
}

class PrefsCertCache extends CertCache {
  const PrefsCertCache();

  @override
  Future<Uint8List?> read(String host) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('masterCert.$host');
    if (raw == null) {
      return null;
    }
    try {
      final decoded = json.decode(raw) as Map;
      final expire = (decoded['expire'] as num).toInt();
      if (expire <= DateTime.now().millisecondsSinceEpoch ~/ 1000) {
        return null;
      }
      final pub = base64.decode(decoded['pub'] as String);
      return pub.length == 32 ? Uint8List.fromList(pub) : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String host, Uint8List pub, int expireUnix) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'masterCert.$host',
      json.encode({'pub': base64.encode(pub), 'expire': expireUnix}),
    );
  }

  @override
  Future<void> clear(String host) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('masterCert.$host');
  }
}

class MemoryCertCache extends CertCache {
  MemoryCertCache();

  final Map<String, (Uint8List, int)> _entries = {};

  @override
  Future<Uint8List?> read(String host) async {
    final entry = _entries[host];
    if (entry == null) {
      return null;
    }
    if (entry.$2 <= DateTime.now().millisecondsSinceEpoch ~/ 1000) {
      _entries.remove(host);
      return null;
    }
    return entry.$1;
  }

  @override
  Future<void> write(String host, Uint8List pub, int expireUnix) async {
    _entries[host] = (pub, expireUnix);
  }

  @override
  Future<void> clear(String host) async {
    _entries.remove(host);
  }
}
