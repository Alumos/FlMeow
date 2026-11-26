import 'dart:convert';

const meshOutboundName = '喵窝';
const meshStateDir = 'meowx-mesh';
const meshStateFile = 'tailscaled.state';
const meshDeviceCidr = '100.64.0.0/10';
const meshDefaultMagicDns = 'meowx.internal';

String meshHostname(String raw, {String fallback = 'meowx'}) {
  var value = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9-]+'), '-')
      .replaceAll(RegExp(r'-{2,}'), '-');
  value = value.replaceAll(RegExp(r'^-+|-+$'), '');
  if (value.length > 63) {
    value = value.substring(0, 63).replaceAll(RegExp(r'-+$'), '');
  }
  return value.isEmpty ? fallback : value;
}

({String name, String? error}) parseMeshCustomHostname(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) {
    return (name: '', error: null);
  }
  final name = meshHostname(trimmed, fallback: '');
  if (name.isEmpty) {
    return (name: '', error: '设备名只能用英文字母、数字和横线');
  }
  return (name: name, error: null);
}

String meshEffectiveHostname({required String custom, required String auto}) =>
    custom.isNotEmpty ? custom : auto;

String meshDnsName(String hostname, String magicDns) =>
    '$hostname.${magicDns.isEmpty ? meshDefaultMagicDns : magicDns}';

int? parseIpv4(String value) {
  final parts = value.trim().split('.');
  if (parts.length != 4) {
    return null;
  }
  var result = 0;
  for (final part in parts) {
    if (part.isEmpty) {
      return null;
    }
    final n = int.tryParse(part);
    if (n == null || n < 0 || n > 255) {
      return null;
    }
    result = (result << 8) | n;
  }
  return result;
}

String _ipv4String(int value) =>
    '${(value >> 24) & 0xff}.${(value >> 16) & 0xff}.${(value >> 8) & 0xff}.${value & 0xff}';

class Ipv4Cidr {
  const Ipv4Cidr(this.network, this.prefix);

  final int network;
  final int prefix;

  static int _mask(int prefix) =>
      prefix == 0 ? 0 : (0xffffffff << (32 - prefix)) & 0xffffffff;

  static Ipv4Cidr? parse(String value) {
    final trimmed = value.trim();
    final slash = trimmed.indexOf('/');
    final ip = parseIpv4(slash == -1 ? trimmed : trimmed.substring(0, slash));
    if (ip == null) {
      return null;
    }
    final prefix = slash == -1
        ? 32
        : int.tryParse(trimmed.substring(slash + 1));
    if (prefix == null || prefix < 0 || prefix > 32) {
      return null;
    }
    return Ipv4Cidr(ip & _mask(prefix), prefix);
  }

  bool contains(int ip) => (ip & _mask(prefix)) == network;

  bool covers(Ipv4Cidr other) =>
      other.prefix >= prefix && contains(other.network);

  bool overlaps(Ipv4Cidr other) => covers(other) || other.covers(this);

  @override
  String toString() => '${_ipv4String(network)}/$prefix';

  @override
  bool operator ==(Object other) =>
      other is Ipv4Cidr && other.network == network && other.prefix == prefix;

  @override
  int get hashCode => Object.hash(network, prefix);
}

List<Ipv4Cidr> subtractCidr(Ipv4Cidr base, Ipv4Cidr hole) {
  if (!base.overlaps(hole)) {
    return [base];
  }
  if (hole.covers(base)) {
    return const [];
  }
  final out = <Ipv4Cidr>[];
  var current = base;
  while (current.prefix < hole.prefix) {
    final next = current.prefix + 1;
    final bit = 1 << (32 - next);
    final low = Ipv4Cidr(current.network, next);
    final high = Ipv4Cidr(current.network | bit, next);
    if (low.covers(hole)) {
      out.add(high);
      current = low;
    } else {
      out.add(low);
      current = high;
    }
  }
  return out;
}

List<String> meshActiveSites(
  Iterable<String> routes,
  Iterable<String> localIPv4s,
) {
  final locals = localIPv4s.map(parseIpv4).nonNulls.toList();
  final out = <String>[];
  for (final route in routes) {
    final cidr = Ipv4Cidr.parse(route);
    if (cidr == null || cidr.prefix == 0) {
      continue;
    }
    if (locals.any(cidr.contains)) {
      continue;
    }
    final formatted = cidr.toString();
    if (!out.contains(formatted)) {
      out.add(formatted);
    }
  }
  return out;
}

List<String> meshTunRoutes({
  required bool enabled,
  required String controlUrl,
  required Iterable<String> sites,
  required Iterable<String> localIPv4s,
}) {
  if (!enabled || controlUrl.isEmpty) {
    return const [];
  }
  return [
    meshDeviceCidr,
    ...meshActiveSites(sites, localIPv4s).where((s) => s != meshDeviceCidr),
  ];
}

({List<String> routeAddress, List<String> routeExclude}) meshAdjustRoutes(
  List<String> routeAddress,
  List<String> routeExclude,
  List<String> meshRoutes,
) {
  final holes = meshRoutes.map(Ipv4Cidr.parse).nonNulls.toList();
  if (holes.isEmpty) {
    return (routeAddress: routeAddress, routeExclude: routeExclude);
  }
  var address = routeAddress;
  if (routeAddress.isNotEmpty) {
    final existing = routeAddress.map(Ipv4Cidr.parse).nonNulls.toList();
    address = [
      ...routeAddress,
      for (final hole in holes)
        if (!existing.any((item) => item.covers(hole))) hole.toString(),
    ];
  }
  final exclude = <String>[];
  for (final entry in routeExclude) {
    final cidr = Ipv4Cidr.parse(entry);
    if (cidr == null) {
      exclude.add(entry);
      continue;
    }
    var parts = [cidr];
    for (final hole in holes) {
      parts = [for (final part in parts) ...subtractCidr(part, hole)];
    }
    if (parts.length == 1 && parts.first == cidr) {
      exclude.add(entry);
    } else {
      exclude.addAll(parts.map((part) => part.toString()));
    }
  }
  return (routeAddress: address, routeExclude: exclude);
}

class MeshInjection {
  const MeshInjection({
    required this.controlUrl,
    required this.hostname,
    this.magicDns = '',
    this.sites = const [],
    this.authKey,
  });

  final String controlUrl;
  final String hostname;
  final String magicDns;
  final List<String> sites;
  final String? authKey;

  Map<String, dynamic> node() => {
    'name': meshOutboundName,
    'type': 'tailscale',
    'control-url': controlUrl,
    'state-dir': meshStateDir,
    'hostname': hostname,
    'accept-routes': true,
    'udp': true,
    if (authKey != null && authKey!.isNotEmpty) 'auth-key': authKey,
  };

  List<String> rules() => [
    'IP-CIDR,$meshDeviceCidr,$meshOutboundName,no-resolve',
    if (magicDns.isNotEmpty) 'DOMAIN-SUFFIX,$magicDns,$meshOutboundName',
    for (final site in sites)
      if (site != meshDeviceCidr) 'IP-CIDR,$site,$meshOutboundName,no-resolve',
  ];

  String get fingerprint =>
      '$controlUrl|$hostname|$magicDns|${sites.join(',')}|${authKey ?? ''}';

  @override
  bool operator ==(Object other) =>
      other is MeshInjection && other.fingerprint == fingerprint;

  @override
  int get hashCode => fingerprint.hashCode;
}

class NetworkingPatch {
  const NetworkingPatch({
    required this.rules,
    this.subscriptionTailscaleNodes = const [],
    this.removed = const [],
  });

  final List<dynamic> rules;
  final List<String> subscriptionTailscaleNodes;
  final List<String> removed;
}

bool _isTailscale(Object? proxy) =>
    proxy is Map && proxy['type']?.toString().toLowerCase() == 'tailscale';

List<String> tailscaleNodeNames(Map<String, dynamic> rawConfig) {
  final proxies = rawConfig['proxies'];
  if (proxies is! List) {
    return const [];
  }
  return [
    for (final proxy in proxies)
      if (_isTailscale(proxy) && proxy['name'] is String)
        proxy['name'] as String,
  ];
}

NetworkingPatch applyMeowNetworking(
  Map<String, dynamic> rawConfig,
  List<dynamic> rules, {
  required bool stripTailscale,
  MeshInjection? mesh,
}) {
  final subscriptionNodes = tailscaleNodeNames(rawConfig);
  final remove = <String>{
    if (stripTailscale || mesh != null) ...subscriptionNodes,
    if (mesh != null)
      for (final proxy
          in (rawConfig['proxies'] is List
              ? rawConfig['proxies'] as List
              : const []))
        if (proxy is Map && proxy['name'] == meshOutboundName) meshOutboundName,
  };
  final newRules = remove.isEmpty
      ? List<dynamic>.of(rules)
      : removeProxies(rawConfig, rules, remove);
  if (mesh == null) {
    return NetworkingPatch(
      rules: newRules,
      subscriptionTailscaleNodes: subscriptionNodes,
      removed: remove.toList(),
    );
  }

  final proxies = rawConfig['proxies'] is List
      ? rawConfig['proxies'] as List
      : <dynamic>[];
  rawConfig['proxies'] = [...proxies, mesh.node()];
  rawConfig['priority-rules'] = mesh.rules();

  if (mesh.magicDns.isNotEmpty) {
    final dns = switch (rawConfig['dns']) {
      Map m => Map<String, dynamic>.from(m),
      _ => <String, dynamic>{},
    };
    final policy = switch (dns['nameserver-policy']) {
      Map m => Map<String, dynamic>.from(m),
      _ => <String, dynamic>{},
    };
    policy['+.${mesh.magicDns}'] = 'ts://$meshOutboundName';
    dns['nameserver-policy'] = policy;
    if (dns['enhanced-mode']?.toString() == 'fake-ip') {
      final filter = dns['fake-ip-filter'] is List
          ? List<dynamic>.from(dns['fake-ip-filter'] as List)
          : <dynamic>[];
      final entry = '+.${mesh.magicDns}';
      if (!filter.contains(entry)) {
        filter.add(entry);
      }
      dns['fake-ip-filter'] = filter;
    }
    rawConfig['dns'] = dns;
  }

  final tun = rawConfig['tun'];
  if (tun is Map) {
    final mutableTun = Map<String, dynamic>.from(tun);
    final adjusted = meshAdjustRoutes(
      _strings(mutableTun['route-address']),
      _strings(mutableTun['route-exclude-address']),
      [meshDeviceCidr, ...mesh.sites],
    );
    mutableTun['route-address'] = adjusted.routeAddress;
    mutableTun['route-exclude-address'] = adjusted.routeExclude;
    rawConfig['tun'] = mutableTun;
  }

  return NetworkingPatch(
    rules: newRules,
    subscriptionTailscaleNodes: subscriptionNodes,
    removed: remove.toList(),
  );
}

List<String> _strings(Object? value) =>
    value is List ? [for (final item in value) item.toString()] : const [];

int? _targetIndex(List<String> parts) {
  if (parts.length < 2) {
    return null;
  }
  return switch (parts.first.trim().toUpperCase()) {
    'MATCH' => 1,
    'SUB-RULE' => null,
    'NOT' ||
    'OR' ||
    'AND' ||
    'DOMAIN-REGEX' ||
    'PROCESS-NAME-REGEX' ||
    'PROCESS-PATH-REGEX' => parts.length - 1,
    _ => parts.length > 2 ? 2 : null,
  };
}

String rewriteRuleTarget(
  String rule,
  Set<String> removed, {
  String replacement = 'DIRECT',
}) {
  final parts = rule.split(',');
  final index = _targetIndex(parts);
  if (index == null || !removed.contains(parts[index].trim())) {
    return rule;
  }
  parts[index] = replacement;
  return parts.join(',');
}

bool _isRemovedTsNameserver(Object? value, Set<String> removed) {
  final text = value?.toString().trim() ?? '';
  for (final scheme in const ['ts://', 'tailscale://']) {
    if (text.toLowerCase().startsWith(scheme)) {
      return removed.contains(text.substring(scheme.length).trim());
    }
  }
  return false;
}

List<dynamic> removeProxies(
  Map<String, dynamic> rawConfig,
  List<dynamic> rules,
  Set<String> names,
) {
  List<dynamic> rewrite(List<dynamic> list) => [
    for (final rule in list)
      rule is String ? rewriteRuleTarget(rule, names) : rule,
  ];
  if (names.isEmpty) {
    return List<dynamic>.of(rules);
  }

  final proxies = rawConfig['proxies'];
  if (proxies is List) {
    rawConfig['proxies'] = [
      for (final proxy in proxies)
        if (!(proxy is Map && names.contains(proxy['name'])))
          proxy is Map && names.contains(proxy['dialer-proxy'])
              ? (Map<String, dynamic>.from(proxy)..remove('dialer-proxy'))
              : proxy,
    ];
  }

  final groups = rawConfig['proxy-groups'];
  if (groups is List) {
    rawConfig['proxy-groups'] = [
      for (final group in groups)
        if (group is! Map || group['proxies'] is! List)
          group
        else
          _withoutMembers(group, names),
    ];
  }

  final subRules = rawConfig['sub-rules'];
  if (subRules is Map) {
    rawConfig['sub-rules'] = {
      for (final entry in subRules.entries)
        entry.key: entry.value is List
            ? rewrite(entry.value as List)
            : entry.value,
    };
  }

  final dns = rawConfig['dns'];
  if (dns is Map) {
    final out = Map<String, dynamic>.from(dns);
    final policy = dns['nameserver-policy'];
    if (policy is Map) {
      final kept = <String, dynamic>{};
      for (final entry in policy.entries) {
        final value = entry.value;
        if (value is List) {
          final left = value
              .where((item) => !_isRemovedTsNameserver(item, names))
              .toList();
          if (left.isNotEmpty) {
            kept[entry.key.toString()] = left.length == value.length
                ? value
                : left;
          }
        } else if (!_isRemovedTsNameserver(value, names)) {
          kept[entry.key.toString()] = value;
        }
      }
      out['nameserver-policy'] = kept;
    }
    for (final key in const [
      'nameserver',
      'fallback',
      'default-nameserver',
      'proxy-server-nameserver',
      'direct-nameserver',
    ]) {
      final value = dns[key];
      if (value is List) {
        out[key] = value
            .where((item) => !_isRemovedTsNameserver(item, names))
            .toList();
      }
    }
    rawConfig['dns'] = out;
  }

  return rewrite(rules);
}

Map<String, dynamic> _withoutMembers(
  Map<dynamic, dynamic> group,
  Set<String> names,
) {
  final members = (group['proxies'] as List)
      .where((member) => !(member is String && names.contains(member)))
      .toList();
  final hasOtherSource =
      (group['use'] is List && (group['use'] as List).isNotEmpty) ||
      group['include-all'] == true ||
      group['include-all-proxies'] == true ||
      group['include-all-providers'] == true;
  if (members.isEmpty && !hasOtherSource) {
    members.add('DIRECT');
  }
  return Map<String, dynamic>.from(group)..['proxies'] = members;
}

int? meshNodeIdFromState(String content) {
  try {
    final root = json.decode(content);
    if (root is! Map) {
      return null;
    }
    String? decode(Object? value) =>
        value is String ? utf8.decode(base64.decode(value)) : null;
    final current = decode(root['_current-profile'])?.trim();
    final profiles = json.decode(decode(root['_profiles']) ?? 'null');
    if (current == null || current.isEmpty || profiles is! Map) {
      return null;
    }
    for (final entry in profiles.entries) {
      final profile = entry.value;
      if (profile is! Map) {
        continue;
      }
      final id = (profile['ID'] ?? entry.key).toString();
      if (profile['Key'] != current &&
          id != current &&
          'profile-$id' != current) {
        continue;
      }
      return int.tryParse(profile['NodeID']?.toString() ?? '');
    }
    return null;
  } catch (_) {
    return null;
  }
}

final _octetPattern = RegExp(r'^(\d{1,3}(?:\.\d{1,3}){0,2})(?:\.\*)+$');

List<String> meshNarrowBypass(List<String> bypass, List<String> meshRoutes) {
  final holes = meshRoutes.map(Ipv4Cidr.parse).nonNulls.toList();
  if (holes.isEmpty) {
    return bypass;
  }
  final out = <String>[];
  for (final entry in bypass) {
    final match = _octetPattern.firstMatch(entry.trim());
    final octets = match?.group(1)!.split('.').map(int.parse).toList();
    if (octets == null || octets.any((octet) => octet > 255)) {
      out.add(entry);
      continue;
    }
    var network = 0;
    for (var i = 0; i < 4; i++) {
      network = (network << 8) | (i < octets.length ? octets[i] : 0);
    }
    final range = Ipv4Cidr(network, octets.length * 8);
    final inside = holes.where(range.overlaps).toList();
    if (inside.isEmpty) {
      out.add(entry);
      continue;
    }
    if (inside.any((hole) => hole.covers(range))) {
      continue;
    }
    out.addAll(_globsExcept(octets, inside));
  }
  return out;
}

List<String> _globsExcept(List<int> prefix, List<Ipv4Cidr> holes) {
  final k = prefix.length;
  final head = prefix.join('.');
  final covered = <int>{};
  final partial = <int, List<Ipv4Cidr>>{};
  for (var v = 0; v < 256; v++) {
    var network = 0;
    final octets = [...prefix, v];
    for (var i = 0; i < 4; i++) {
      network = (network << 8) | (i < octets.length ? octets[i] : 0);
    }
    final sub = Ipv4Cidr(network, (k + 1) * 8);
    final hit = holes.where(sub.overlaps).toList();
    if (hit.isEmpty) {
      continue;
    }
    if (hit.any((hole) => hole.covers(sub))) {
      covered.add(v);
    } else {
      partial[v] = hit;
    }
  }
  final allowed = {for (var v = 0; v < 256; v++) v}
    ..removeAll(covered)
    ..removeAll(partial.keys);
  final out = [for (final glob in _decimalGlobs(allowed)) '$head.$glob'];
  for (final entry in partial.entries) {
    if (k + 1 < 4) {
      out.addAll(_globsExcept([...prefix, entry.key], entry.value));
    }
  }
  return out;
}

List<String> _decimalGlobs(Set<int> allowed) {
  final out = <String>[];
  List<int> withPrefix(String prefix) => [
    for (var v = 0; v < 256; v++)
      if (v.toString().startsWith(prefix)) v,
  ];
  void walk(String prefix) {
    final values = withPrefix(prefix);
    if (values.isEmpty) {
      return;
    }
    if (values.every(allowed.contains)) {
      out.add(values.length == 1 ? '$prefix.*' : '$prefix*');
      return;
    }
    final self = int.parse(prefix);
    if (self < 256 && allowed.contains(self)) {
      out.add('$prefix.*');
    }
    if (prefix == '0') {
      return;
    }
    for (var d = 0; d < 10; d++) {
      walk('$prefix$d');
    }
  }

  for (final digit in const [
    '0',
    '1',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
  ]) {
    walk(digit);
  }
  return out;
}
