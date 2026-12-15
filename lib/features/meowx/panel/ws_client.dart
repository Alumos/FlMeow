import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:fl_clash/common/print.dart';

import 'client.dart';
import 'crypto.dart';
import 'models.dart';

typedef PanelWsConnector =
    Future<({WebSocket socket, HttpClient? httpClient})> Function(
      Uri uri,
      Map<String, dynamic> headers,
    );

class PanelWsClient {
  PanelWsClient({
    required this.client,
    required this.token,
    required this.onSubscriptionChanged,
    required this.onSessionExpired,
    PanelWsConnector? connector,
    this.keepaliveInterval = const Duration(seconds: 55),
    this.initialBackoff = const Duration(seconds: 2),
    this.maxBackoff = const Duration(seconds: 60),
  }) : _connector = connector ?? _defaultConnect;

  final PanelClient client;
  final String token;
  final void Function(String rev) onSubscriptionChanged;
  final void Function() onSessionExpired;
  final PanelWsConnector _connector;
  final Duration keepaliveInterval;
  final Duration initialBackoff;
  final Duration maxBackoff;

  bool _started = false;
  bool _disposed = false;
  WebSocket? _socket;
  HttpClient? _httpClient;
  StreamSubscription<dynamic>? _sub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  Future<void> _txQueue = Future<void>.value();
  Future<void> _rxQueue = Future<void>.value();
  int _c2sCounter = 0;
  int _nextS2cCounter = 0;
  int _quickDrops = 0;
  Duration? _backoff;
  String? _lastSubRev;

  static Uri wsUriForBase(String base) {
    final parsed = Uri.parse(PanelClient.normalizeBase(base));
    final scheme = parsed.scheme == 'http' ? 'ws' : 'wss';
    final path = parsed.path.endsWith('/')
        ? parsed.path.substring(0, parsed.path.length - 1)
        : parsed.path;
    return parsed.replace(
      scheme: scheme,
      path: '$path/api/secure/ws',
      query: null,
      fragment: null,
    );
  }

  static Future<({WebSocket socket, HttpClient? httpClient})> _defaultConnect(
    Uri uri,
    Map<String, dynamic> headers,
  ) async {
    final httpClient = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final socket = await WebSocket.connect(
        uri.toString(),
        headers: headers,
        customClient: httpClient,
      );
      return (socket: socket, httpClient: httpClient);
    } catch (_) {
      httpClient.close(force: true);
      rethrow;
    }
  }

  void start() {
    if (_started || _disposed) {
      return;
    }
    _started = true;
    unawaited(_connect());
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _pingTimer?.cancel();
    _pingTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      unawaited(socket.close());
    }
    _httpClient?.close(force: true);
    _httpClient = null;
  }

  Future<void> _connect() async {
    if (_disposed) {
      return;
    }
    final openedAt = DateTime.now();
    var receivedValidFrame = false;
    try {
      final masterPub = await client.masterPub();
      if (_disposed) {
        return;
      }
      final ephemeral = await MeowCrypto.newEphemeral();
      final keys = await MeowCrypto.wsKeys(
        ephemeral: ephemeral,
        masterPub: masterPub,
      );
      final uri = wsUriForBase(client.base);
      final conn = await _connector(uri, {
        HttpHeaders.userAgentHeader: PanelClient.userAgent,
      });
      if (_disposed) {
        await conn.socket.close();
        conn.httpClient?.close(force: true);
        return;
      }
      _socket = conn.socket;
      _httpClient = conn.httpClient;
      _c2sCounter = 0;
      _nextS2cCounter = 0;
      _txQueue = Future<void>.value();
      _rxQueue = Future<void>.value();

      final ePub = (await ephemeral.extractPublicKey()).bytes;
      conn.socket.add(ePub);
      await _sendEncrypted(conn.socket, keys.c2s, {
        'token': token,
        'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'nonce': _uuid(),
        'caps': const <String>[],
      });

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(keepaliveInterval, (_) {
        if (_disposed || !identical(_socket, conn.socket)) {
          return;
        }
        unawaited(
          _sendEncrypted(conn.socket, keys.c2s, const {'type': 'ping'}),
        );
      });

      final done = Completer<void>();
      _sub = conn.socket.listen(
        (dynamic event) {
          if (_disposed || event is! List<int>) {
            return;
          }
          _rxQueue = _rxQueue.then((_) async {
            if (_disposed || !identical(_socket, conn.socket)) {
              return;
            }
            try {
              final opened = await MeowCrypto.openWsFrame(event, key: keys.s2c);
              if (opened.counter < _nextS2cCounter) {
                return;
              }
              _nextS2cCounter = opened.counter + 1;
              receivedValidFrame = true;
              _quickDrops = 0;
              _handleMessage(opened.plain);
            } catch (error) {
              commonPrint.log('MeowX ws decrypt failed: $error');
              await conn.socket.close();
            }
          });
        },
        onError: (Object error) {
          commonPrint.log('MeowX ws stream error: $error');
          if (!done.isCompleted) {
            done.complete();
          }
        },
        onDone: () {
          if (!done.isCompleted) {
            done.complete();
          }
        },
        cancelOnError: true,
      );

      await done.future;
      await _rxQueue;
    } catch (error) {
      commonPrint.log('MeowX ws connect failed: $error');
    } finally {
      _cleanupSocket();
    }

    if (_disposed) {
      return;
    }
    final lived = DateTime.now().difference(openedAt);
    if (lived >= const Duration(seconds: 15)) {
      _quickDrops = 0;
      _backoff = null;
    } else if (!receivedValidFrame && lived < const Duration(seconds: 3)) {
      _quickDrops += 1;
      if (_quickDrops >= 2 && await _confirmSessionExpired()) {
        dispose();
        onSessionExpired();
        return;
      }
    }
    _scheduleReconnect();
  }

  Future<void> _sendEncrypted(
    WebSocket socket,
    SecretKey key,
    Map<String, dynamic> payload,
  ) {
    final job = _txQueue.then((_) async {
      if (_disposed || !identical(_socket, socket)) {
        return;
      }
      final counter = _c2sCounter++;
      final frame = await MeowCrypto.sealWsFrame(
        utf8.encode(json.encode(payload)),
        key: key,
        counter: counter,
      );
      if (!_disposed && identical(_socket, socket)) {
        socket.add(frame);
      }
    });
    _txQueue = job.catchError((Object error) {
      commonPrint.log('MeowX ws send failed: $error');
    });
    return job;
  }

  void _handleMessage(List<int> plain) {
    final decoded = json.decode(utf8.decode(plain));
    if (decoded is! Map) {
      return;
    }
    final type = decoded['type']?.toString() ?? '';
    if (type != 'subscription_changed') {
      return;
    }
    final rev = decoded['rev']?.toString() ?? '';
    if (rev.isNotEmpty && rev == _lastSubRev) {
      return;
    }
    if (rev.isNotEmpty) {
      _lastSubRev = rev;
    }
    onSubscriptionChanged(rev);
  }

  Future<bool> _confirmSessionExpired() async {
    try {
      await client.profile(token);
      return false;
    } catch (error) {
      return isUnauthorizedError(error);
    }
  }

  void _cleanupSocket() {
    _pingTimer?.cancel();
    _pingTimer = null;
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      unawaited(socket.close());
    }
    _httpClient?.close(force: true);
    _httpClient = null;
  }

  void _scheduleReconnect() {
    if (_disposed) {
      return;
    }
    final delay = _backoff ?? initialBackoff;
    final nextMs = delay.inMilliseconds * 2;
    _backoff = Duration(
      milliseconds: nextMs > maxBackoff.inMilliseconds
          ? maxBackoff.inMilliseconds
          : nextMs,
    );
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      if (!_disposed) {
        unawaited(_connect());
      }
    });
  }

  static String _uuid() {
    final bytes = MeowCrypto.randomBytes(16);
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
