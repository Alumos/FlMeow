class PanelException implements Exception {
  const PanelException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MeshApiException extends PanelException {
  const MeshApiException(this.status, super.message);

  final int status;
}

enum MeshErrorAction { relogin, recheck, conflict, backoff, unreachable, other }

MeshErrorAction meshErrorAction(Object error) {
  final status = error is MeshApiException ? error.status : null;
  return switch (status) {
    401 => MeshErrorAction.relogin,
    403 => MeshErrorAction.recheck,
    409 => MeshErrorAction.conflict,
    429 || 503 => MeshErrorAction.backoff,
    502 => MeshErrorAction.unreachable,
    _ => MeshErrorAction.other,
  };
}

String meshErrorText(Object error, {String? reason, int? deviceLimit}) {
  return switch (meshErrorAction(error)) {
    MeshErrorAction.relogin => '登录已过期，请重新登录',
    MeshErrorAction.recheck =>
      reason == 'not_admin'
          ? '喵窝没有对这个账号开放，请联系管理员'
          : (error is PanelException ? error.message : error.toString()),
    MeshErrorAction.conflict =>
      reason == 'disabled'
          ? '主控已关闭喵窝'
          : (deviceLimit != null && deviceLimit > 0
                ? '设备数已达上限（$deviceLimit 台）'
                : '设备数已达上限'),
    MeshErrorAction.backoff => '主控忙，稍后再试',
    MeshErrorAction.unreachable => '主控暂时连不上组网服务，稍后再试',
    MeshErrorAction.other =>
      error is PanelException ? error.message : error.toString(),
  };
}

Duration meshBackoff(int failures) {
  final n = failures < 1 ? 1 : (failures > 6 ? 6 : failures);
  final duration = Duration(seconds: 15 * (1 << (n - 1)));
  return duration > const Duration(minutes: 5)
      ? const Duration(minutes: 5)
      : duration;
}

bool isUnauthorizedError(Object error) {
  if (error is MeshApiException && error.status == 401) {
    return true;
  }
  return error is PanelException &&
      error.message.trim().toLowerCase() == 'unauthorized';
}

class MeowAccount {
  const MeowAccount({
    this.host = '',
    this.token = '',
    this.nickname = '',
    this.avatarUrl = '',
  });

  final String host;
  final String token;
  final String nickname;
  final String avatarUrl;

  bool get isLoggedIn => token.isNotEmpty;
  bool get isSessionExpired => token.isEmpty && nickname.isNotEmpty;

  MeowAccount copyWith({
    String? host,
    String? token,
    String? nickname,
    String? avatarUrl,
  }) {
    return MeowAccount(
      host: host ?? this.host,
      token: token ?? this.token,
      nickname: nickname ?? this.nickname,
      avatarUrl: avatarUrl ?? this.avatarUrl,
    );
  }

  Map<String, dynamic> toJson() => {
    'host': host,
    'token': token,
    'nickname': nickname,
    'avatarUrl': avatarUrl,
  };

  factory MeowAccount.fromJson(Map<String, dynamic> json) {
    return MeowAccount(
      host: json['host']?.toString() ?? '',
      token: json['token']?.toString() ?? '',
      nickname: json['nickname']?.toString() ?? '',
      avatarUrl: json['avatarUrl']?.toString() ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MeowAccount &&
      other.host == host &&
      other.token == token &&
      other.nickname == nickname &&
      other.avatarUrl == avatarUrl;

  @override
  int get hashCode => Object.hash(host, token, nickname, avatarUrl);
}

sealed class LoginResult {
  const LoginResult();
}

class LoginSuccess extends LoginResult {
  const LoginSuccess({
    required this.token,
    required this.username,
    required this.nickname,
    required this.avatarUrl,
  });

  final String token;
  final String username;
  final String nickname;
  final String avatarUrl;

  static LoginSuccess? tryParse(Map<String, dynamic> json) {
    final token = json['token']?.toString();
    if (token == null || token.isEmpty) {
      return null;
    }
    final username = json['username']?.toString() ?? '';
    final nickname = json['nickname']?.toString() ?? '';
    return LoginSuccess(
      token: token,
      username: username,
      nickname: nickname.isNotEmpty ? nickname : username,
      avatarUrl: json['avatar_url']?.toString() ?? '',
    );
  }
}

class LoginNeeds2FA extends LoginResult {
  const LoginNeeds2FA(this.twoFactorToken);

  final String twoFactorToken;
}

class AccountProfile {
  const AccountProfile({required this.nickname, required this.avatarUrl});

  final String nickname;
  final String avatarUrl;

  static AccountProfile? tryParse(Map<String, dynamic> json) {
    final username = json['username']?.toString() ?? '';
    if (username.isEmpty) {
      return null;
    }
    final nickname = json['nickname']?.toString() ?? '';
    return AccountProfile(
      nickname: nickname.isNotEmpty ? nickname : username,
      avatarUrl: json['avatar_url']?.toString() ?? '',
    );
  }
}

String absoluteAvatarUrl(String raw, String base) {
  final s = raw.trim();
  if (s.isEmpty) {
    return '';
  }
  final uri = Uri.tryParse(s);
  if (uri == null || uri.hasScheme || !s.startsWith('/')) {
    return s;
  }
  final baseUri = Uri.tryParse(base.trim());
  if (baseUri == null || !baseUri.hasScheme || baseUri.host.isEmpty) {
    return s;
  }
  return baseUri.resolveUri(uri).toString();
}

({String base, String code})? parseLoginLink(Uri uri) {
  if (uri.scheme != 'miaomiaowu' || uri.host != 'login') {
    return null;
  }
  var host = uri.queryParameters['host'] ?? '';
  final code = uri.queryParameters['code'] ?? '';
  if (host.isEmpty || code.isEmpty) {
    return null;
  }
  if (!host.startsWith('http://') && !host.startsWith('https://')) {
    host = 'https://$host';
  }
  if (host.endsWith('/')) {
    host = host.substring(0, host.length - 1);
  }
  return (base: host, code: code);
}

class RemoteSubscription {
  const RemoteSubscription({
    required this.name,
    required this.filename,
    required this.subscriptionPath,
    this.expireAt,
    this.trafficUsed,
    this.trafficTotal,
  });

  final String name;
  final String filename;
  final String subscriptionPath;
  final DateTime? expireAt;
  final int? trafficUsed;
  final int? trafficTotal;

  static List<RemoteSubscription> parseList(dynamic json) {
    final list = switch (json) {
      List l => l,
      Map m =>
        (m['subscriptions'] ?? m['items'] ?? m['data']) is List
            ? (m['subscriptions'] ?? m['items'] ?? m['data']) as List
            : const [],
      _ => const [],
    };
    return [
      for (final item in list)
        if (item is Map)
          RemoteSubscription(
            name:
                item['name']?.toString() ??
                item['filename']?.toString() ??
                '订阅',
            filename: item['filename']?.toString() ?? '',
            subscriptionPath: item['subscription_path']?.toString() ?? '',
            expireAt: DateTime.tryParse(item['expire_at']?.toString() ?? ''),
            trafficUsed: _parseInt(item['traffic_used']),
            trafficTotal: _parseInt(item['traffic_total']),
          ),
    ];
  }

  String downloadUrl(String base, {required String subscriptionToken}) {
    final trimmed = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    if (subscriptionPath.isNotEmpty) {
      final url = subscriptionPath.startsWith('/')
          ? '$trimmed$subscriptionPath'
          : '$trimmed/$subscriptionPath';
      final uri = Uri.tryParse(url);
      if (uri == null ||
          _normalizedPath(uri.path).startsWith('/x/') ||
          uri.queryParameters.containsKey('token') ||
          subscriptionToken.isEmpty) {
        return url;
      }
      return uri
          .replace(
            queryParameters: {
              ...uri.queryParameters,
              'token': subscriptionToken,
            },
          )
          .toString();
    }
    final query = Uri(
      queryParameters: {
        'token': subscriptionToken,
        'filename': filename,
        't': 'clash',
      },
    ).query;
    return '$trimmed/api/clash/subscribe?$query';
  }
}

List<RemoteSubscription> notDownloadedSubscriptions({
  required List<RemoteSubscription> remote,
  required String host,
  required Iterable<String> localUrls,
}) {
  final locals = [
    for (final url in localUrls)
      if (url.isNotEmpty) ?Uri.tryParse(url),
  ];
  final localShortPaths = {
    for (final uri in locals)
      if (_normalizedPath(uri.path).startsWith('/x/'))
        _normalizedPath(uri.path),
  };
  final localApis = {for (final uri in locals) ?_apiIdentity(uri)};
  final panelHost = Uri.tryParse(host)?.host.toLowerCase() ?? '';
  return [
    for (final sub in remote)
      if (!_isDownloaded(sub, locals, localShortPaths, localApis, panelHost))
        sub,
  ];
}

bool _isDownloaded(
  RemoteSubscription sub,
  List<Uri> locals,
  Set<String> localShortPaths,
  Set<String> localApis,
  String panelHost,
) {
  final parsed = sub.subscriptionPath.isEmpty
      ? null
      : Uri.tryParse(sub.subscriptionPath);
  if (parsed != null && parsed.path.isNotEmpty) {
    final path = _normalizedPath(parsed.path);
    if (path.startsWith('/x/')) {
      if (localShortPaths.contains(path)) {
        return true;
      }
    } else if (panelHost.isNotEmpty) {
      final id = _apiIdentity(
        Uri(
          scheme: 'https',
          host: panelHost,
          path: path,
          query: parsed.hasQuery ? parsed.query : null,
        ),
      );
      if (id != null && localApis.contains(id)) {
        return true;
      }
    }
  }
  if (panelHost.isEmpty || sub.filename.isEmpty) {
    return false;
  }
  return locals.any(
    (uri) =>
        uri.host.toLowerCase() == panelHost &&
        _normalizedPath(uri.path) == '/api/clash/subscribe' &&
        uri.queryParameters['filename'] == sub.filename,
  );
}

String? _apiIdentity(Uri uri) {
  final host = uri.host.toLowerCase();
  final path = _normalizedPath(uri.path);
  if (host.isEmpty || path == '/' || path.startsWith('/x/')) {
    return null;
  }
  final query = [
    for (final entry in uri.queryParameters.entries)
      if (entry.key != 'token' && entry.key != 't')
        '${entry.key}=${entry.value}',
  ]..sort();
  return '$host$path?${query.join('&')}';
}

String _normalizedPath(String path) {
  var value = path.startsWith('/') ? path : '/$path';
  while (value.length > 1 && value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

class MeshServer {
  const MeshServer({required this.name, required this.meshIp, this.serverId});

  final String name;
  final String meshIp;
  final int? serverId;

  static MeshServer? parse(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final name = (raw['name']?.toString() ?? '').trim();
    final ip = (raw['mesh_ip']?.toString() ?? '').trim();
    if (name.isEmpty || ip.isEmpty) {
      return null;
    }
    return MeshServer(
      name: name,
      meshIp: ip,
      serverId: _parseInt(raw['server_id']),
    );
  }
}

class MeshPanelStatus {
  const MeshPanelStatus({
    required this.available,
    this.reason = '',
    this.message = '',
    this.controlUrl = '',
    this.magicDns = '',
    this.joinedAdmin = '',
    this.accessScope = '',
    this.deviceLimit,
    this.servers = const [],
  });

  final bool available;
  final String reason;
  final String message;
  final String controlUrl;
  final String magicDns;
  final String joinedAdmin;
  final String accessScope;
  final int? deviceLimit;
  final List<MeshServer> servers;

  static MeshPanelStatus parse(Map<String, dynamic> raw) {
    final err = raw['error']?.toString() ?? '';
    if (err.isNotEmpty && raw['available'] == null) {
      throw PanelException(err);
    }
    final available = raw['available'] == true;
    return MeshPanelStatus(
      available: available,
      reason: available ? '' : (raw['reason']?.toString() ?? 'disabled'),
      message: raw['message']?.toString() ?? '',
      controlUrl: raw['control_url']?.toString() ?? '',
      magicDns: raw['magic_dns']?.toString() ?? '',
      joinedAdmin: (raw['joined_admin']?.toString() ?? '').trim(),
      accessScope: (raw['access_scope']?.toString() ?? '').trim().toLowerCase(),
      deviceLimit: _parseInt(raw['device_limit']),
      servers: [
        for (final item
            in (raw['servers'] is List ? raw['servers'] as List : const []))
          ?MeshServer.parse(item),
      ],
    );
  }
}

String? meshAccessScopeText(String scope, {bool isZh = true}) {
  return switch (scope) {
    'servers' => isZh ? '仅服务器' : 'Servers only',
    'sites' => isZh ? '服务器 + 管理员站点' : 'Servers + Admin sites',
    'full' => isZh ? '完全互通' : 'Full mesh',
    _ => null,
  };
}

String meshDeviceLimitText(int limit, {bool isZh = true}) =>
    limit <= 0 ? (isZh ? '不限' : 'Unlimited') : (isZh ? '$limit 台' : '$limit');

String meshReasonText(String reason, String message) {
  if (message.isNotEmpty) {
    return message;
  }
  return switch (reason) {
    'disabled' => '主控没有开启喵窝',
    'starting' => '主控的喵窝正在启动',
    'not_admin' => '喵窝没有对这个账号开放，请联系管理员',
    _ => '主控暂不可用（$reason）',
  };
}

class MeshSite {
  const MeshSite({
    required this.id,
    required this.original,
    required this.advertised,
    this.mapped = false,
  });

  final int id;
  final String original;
  final String advertised;
  final bool mapped;

  static MeshSite? parse(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = _parseInt(raw['id']);
    final original = raw['original']?.toString() ?? '';
    if (id == null || original.isEmpty) {
      return null;
    }
    final advertised = raw['advertised']?.toString() ?? '';
    return MeshSite(
      id: id,
      original: original,
      advertised: advertised.isEmpty ? original : advertised,
      mapped: raw['mapped'] == true,
    );
  }
}

class MeshEnrollment {
  const MeshEnrollment({
    required this.authKey,
    this.controlUrl = '',
    this.magicDns = '',
    this.sites = const [],
  });

  final String authKey;
  final String controlUrl;
  final String magicDns;
  final List<MeshSite> sites;

  static MeshEnrollment parse(Map<String, dynamic> raw) {
    final key = raw['auth_key']?.toString() ?? '';
    if (key.isEmpty) {
      throw PanelException(raw['error']?.toString() ?? '主控没有给入网 key');
    }
    return MeshEnrollment(
      authKey: key,
      controlUrl: raw['control_url']?.toString() ?? '',
      magicDns: raw['magic_dns']?.toString() ?? '',
      sites: [
        for (final item
            in (raw['sites'] is List ? raw['sites'] as List : const []))
          ?MeshSite.parse(item),
      ],
    );
  }
}

class MeshDevice {
  const MeshDevice({
    required this.id,
    required this.name,
    this.ipv4 = '',
    this.online = false,
    this.lastSeen,
    this.routes = const [],
    this.pendingRoutes = const [],
    this.dnsName = '',
    this.username = '',
  });

  final int id;
  final String name;
  final String ipv4;
  final bool online;
  final DateTime? lastSeen;
  final List<String> routes;
  final List<String> pendingRoutes;
  final String dnsName;
  final String username;

  bool get isSiteRouter => ipv4.isEmpty && dnsName.isEmpty && routes.isNotEmpty;

  static MeshDevice? parse(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = _parseInt(raw['id']);
    if (id == null) {
      return null;
    }
    final seen = DateTime.tryParse(raw['last_seen']?.toString() ?? '');
    return MeshDevice(
      id: id,
      name: raw['name']?.toString() ?? '#$id',
      ipv4: raw['ipv4']?.toString() ?? '',
      online: raw['online'] == true,
      lastSeen: seen == null || seen.year < 2000 ? null : seen,
      routes: _parseStrings(raw['routes']),
      pendingRoutes: _parseStrings(raw['pending_routes']),
      dnsName: raw['dns_name']?.toString() ?? '',
      username: raw['username']?.toString() ?? '',
    );
  }
}

class MeshDeviceList {
  const MeshDeviceList({
    this.devices = const [],
    this.sites = const [],
    this.sharedDevices = const [],
    this.complete = true,
  });

  final List<MeshDevice> devices;
  final List<MeshSite> sites;
  final List<MeshDevice> sharedDevices;
  final bool complete;

  static MeshDeviceList parse(Map<String, dynamic> raw) {
    final err = raw['error']?.toString() ?? '';
    if (err.isNotEmpty && raw['devices'] == null && raw['sites'] == null) {
      throw PanelException(err);
    }
    return MeshDeviceList(
      devices: [
        for (final item
            in (raw['devices'] is List ? raw['devices'] as List : const []))
          ?MeshDevice.parse(item),
      ],
      sites: [
        for (final item
            in (raw['sites'] is List ? raw['sites'] as List : const []))
          ?MeshSite.parse(item),
      ],
      sharedDevices: [
        for (final item
            in (raw['shared_devices'] is List
                ? raw['shared_devices'] as List
                : const []))
          ?MeshDevice.parse(item),
      ],
      complete: err.isEmpty,
    );
  }
}

class TailscalePeer {
  const TailscalePeer({
    this.id,
    required this.name,
    this.dnsName = '',
    this.addresses = const [],
    this.online = false,
    this.active = false,
    this.curAddr = '',
    this.relay = '',
    this.lastSeen,
  });

  final int? id;
  final String name;
  final String dnsName;
  final List<String> addresses;
  final bool online;
  final bool active;
  final String curAddr;
  final String relay;
  final DateTime? lastSeen;

  bool get direct => curAddr.isNotEmpty;

  String get pathText {
    if (direct) {
      return '直连';
    }
    if (!active) {
      return '空闲';
    }
    return relay.isEmpty ? '中继' : '中继 · $relay';
  }

  static TailscalePeer? tryParse(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    return TailscalePeer(
      id: _parseInt(raw['id']),
      name: raw['name']?.toString() ?? '',
      dnsName: raw['dnsName']?.toString() ?? '',
      addresses: _parseStrings(raw['addresses']),
      online: raw['online'] == true,
      active: raw['active'] == true,
      curAddr: raw['curAddr']?.toString() ?? '',
      relay: raw['relay']?.toString() ?? '',
      lastSeen: DateTime.tryParse(raw['lastSeen']?.toString() ?? ''),
    );
  }
}

class TailscaleRuntimeStatus {
  const TailscaleRuntimeStatus({
    required this.state,
    this.authUrl = '',
    this.self,
    this.peers = const [],
    this.health = const [],
  });

  final String state;
  final String authUrl;
  final TailscalePeer? self;
  final List<TailscalePeer> peers;
  final List<String> health;

  bool get running => state == 'Running';
  bool get needsLogin => state == 'NeedsLogin';

  String get stateText => switch (state) {
    'Running' => '已连接',
    'NeedsLogin' => '需要登录',
    'NeedsMachineAuth' => '等待管理员批准',
    'Stopped' => '已停止',
    'NotStarted' => '未启动',
    _ => '连接中…',
  };

  TailscalePeer? peerFor({int? id, String ip = ''}) {
    for (final peer in peers) {
      if (id != null && peer.id == id) {
        return peer;
      }
    }
    if (ip.isEmpty) {
      return null;
    }
    for (final peer in peers) {
      if (peer.addresses.contains(ip)) {
        return peer;
      }
    }
    return null;
  }

  static TailscaleRuntimeStatus? tryParse(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final target = raw.containsKey('status') ? raw['status'] : raw;
    if (target is! Map) {
      return null;
    }
    return TailscaleRuntimeStatus(
      state: target['state']?.toString() ?? '',
      authUrl: target['authURL']?.toString() ?? '',
      self: TailscalePeer.tryParse(target['self']),
      peers: [
        for (final item
            in (target['peers'] is List ? target['peers'] as List : const []))
          ?TailscalePeer.tryParse(item),
      ],
      health: _parseStrings(target['health']),
    );
  }

  static ({TailscaleRuntimeStatus? status, String? error}) parseEnvelope(
    Map<String, dynamic>? raw,
  ) {
    if (raw == null) {
      return (status: null, error: null);
    }
    final err = raw['error']?.toString();
    final hasStatusKey = raw.containsKey('status');
    final status = hasStatusKey
        ? TailscaleRuntimeStatus.tryParse(raw['status'])
        : (raw.containsKey('state')
              ? TailscaleRuntimeStatus.tryParse(raw)
              : null);
    return (status: status, error: (err == null || err.isEmpty) ? null : err);
  }
}

List<String> _parseStrings(Object? raw) => [
  for (final item in (raw is List ? raw : const []))
    if (item != null && item.toString().trim().isNotEmpty)
      item.toString().trim(),
];

int? _parseInt(Object? value) => switch (value) {
  int i => i,
  num n => n.toInt(),
  String s => int.tryParse(s),
  _ => null,
};
