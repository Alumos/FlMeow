import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/exception.dart';

const meowxCompatVersion = '0.5.5';

const clashCompatUa = 'clash.meta';

const subscriptionShareLinkMessage =
    '订阅返回的是通用订阅（vmess:// 等分享链接的列表），不是 Clash 配置，暂不支持导入；请换用 Clash 格式的订阅链接';

String meowxSubscriptionUa({String? platform}) {
  final os = platform ?? _platformName();
  return 'mihomo/1.19.0 MeowX/$meowxCompatVersion ($os)';
}

String _platformName() {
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

String? subscriptionTitle(String? header) {
  if (header == null) {
    return null;
  }
  var value = header.trim();
  if (value.isEmpty) {
    return null;
  }
  if (value.toLowerCase().startsWith('base64:')) {
    try {
      value = utf8.decode(
        base64.decode(base64.normalize(value.substring(7).trim())),
      );
    } catch (_) {
      return null;
    }
  }
  value = value.trim();
  return value.isEmpty ? null : value;
}

Duration subscriptionUpdateInterval(String? header, {int defaultHours = 24}) {
  final hours = int.tryParse((header ?? '').trim());
  if (hours == null || hours <= 0) {
    return Duration(hours: defaultHours);
  }
  return Duration(hours: hours);
}

Future<T> fetchClashSubscription<T>(
  Future<T> Function(String? userAgent) get,
  List<int> Function(T response) bytesOf,
) async {
  final first = await get(null);
  if (!isShareLinkSubscription(bytesOf(first))) {
    return first;
  }
  final retry = await get(clashCompatUa);
  if (!isShareLinkSubscription(bytesOf(retry))) {
    return retry;
  }
  throw const MessageException(subscriptionShareLinkMessage);
}

const _shareLinkSchemes = {
  'vmess',
  'vless',
  'ss',
  'ssr',
  'trojan',
  'hysteria',
  'hysteria2',
  'hy2',
  'tuic',
  'anytls',
  'wireguard',
  'socks5',
  'mieru',
};

bool isShareLinkSubscription(List<int> bytes) {
  final text = utf8.decode(bytes, allowMalformed: true).trim();
  if (text.isEmpty) {
    return false;
  }
  return _mostlyShareLinks(text) || _mostlyShareLinks(_tryBase64(text) ?? '');
}

bool _mostlyShareLinks(String text) {
  final lines = [
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (lines.isEmpty) {
    return false;
  }
  final links = lines.where((line) {
    final index = line.indexOf('://');
    return index > 0 &&
        _shareLinkSchemes.contains(line.substring(0, index).toLowerCase());
  }).length;
  return links > 0 && links * 2 >= lines.length;
}

String? _tryBase64(String text) {
  final compact = text.replaceAll(RegExp(r'\s'), '');
  if (!RegExp(r'^[A-Za-z0-9+/_-]+=*$').hasMatch(compact)) {
    return null;
  }
  try {
    final normalized = base64.normalize(
      compact.replaceAll('-', '+').replaceAll('_', '/'),
    );
    return utf8.decode(base64.decode(normalized), allowMalformed: true);
  } on FormatException {
    return null;
  }
}
