import 'dart:async';

import 'package:fl_clash/common/link.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StreamController<Uri> links;
  late List<String> received;

  setUp(() {
    links = StreamController<Uri>.broadcast();
    received = [];
    linkManager.uriLinkStream = () => links.stream;
  });

  tearDown(() async {
    linkManager.destroy();
    await links.close();
  });

  Future<void> listen() async {
    await linkManager.initAppLinksListen(received.add);
  }

  Future<void> emit(String uri) async {
    links.add(Uri.parse(uri));
    await Future<void>.delayed(Duration.zero);
  }

  test('LinkManager is a singleton', () {
    expect(LinkManager(), same(linkManager));
  });

  test('an install-config link reports its url', () async {
    await listen();

    await emit('flmeowpre://install-config?url=https://example.com/a.yaml');

    expect(received, ['https://example.com/a.yaml']);
  });

  test('an install-config link without a url is ignored', () async {
    await listen();

    await emit('flmeowpre://install-config');

    expect(received, isEmpty);
  });

  test('an install-config link with a blank url is ignored', () async {
    await listen();

    await emit('flmeowpre://install-config?url=');
    await emit('flmeowpre://install-config?url=%20');

    expect(received, isEmpty);
  });

  test(
    'an install-config link with a share link delivers it for confirmation',
    () async {
      await listen();
      const share = 'ss://YWVzLTI1Ni1nY206cGFzcw@1.2.3.4:8388#node';

      await emit(
        'clash://install-config?url=${Uri.encodeQueryComponent(share)}',
      );
      await emit(
        'flmeowpre://install-config?url=${Uri.encodeQueryComponent('vless://uuid@example.com:443#v')}',
      );

      expect(received, [share, 'vless://uuid@example.com:443#v']);
    },
  );

  test(
    'an install-config link with a non-http or control-char url is ignored',
    () async {
      await listen();

      await emit('flmeowpre://install-config?url=file:///etc/passwd');
      await emit(
        'flmeowpre://install-config?url=https://example.com/a.yaml%0Aevil',
      );
      await emit(
        'flmeowpre://install-config?url=${Uri.encodeQueryComponent('ss://abc@1.2.3.4:443\x07#bad')}',
      );
      await emit(
        'flmeowpre://install-config?url=${Uri.encodeQueryComponent('vless://a@b:443#\u202Ertl')}',
      );

      expect(received, isEmpty);
    },
  );

  test('a link for another host is ignored', () async {
    await listen();

    await emit('flmeowpre://open-profile?url=https://example.com/a.yaml');

    expect(received, isEmpty);
  });

  test('listening again replaces the previous subscription', () async {
    await listen();
    final first = linkManager.subscription;

    await listen();

    expect(linkManager.subscription, isNot(same(first)));

    await emit('flmeowpre://install-config?url=https://example.com/a.yaml');

    expect(received, ['https://example.com/a.yaml']);
  });

  test('a link with a scheme the app does not claim is ignored', () async {
    await listen();

    await emit('https://install-config?url=https://example.com/a.yaml');

    expect(received, isEmpty);
  });

  group('androidLinks', () {
    const channel = MethodChannel('test/link');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<void> push(String link) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('link', link)),
        (_) {},
      );
    }

    test('delivers the held links, then pushed ones', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return ['flmeowpre://install-config?url=https://example.com/a.yaml'];
      });
      final uris = <Uri>[];
      final subscription = androidLinks(channel).listen(uris.add);
      await pumpEventQueue();

      await push('flmeowpre://install-config?url=https://example.com/b.yaml');
      await pumpEventQueue();

      expect(calls, ['takeLinks']);
      expect(uris.map((uri) => uri.queryParameters['url']), [
        'https://example.com/a.yaml',
        'https://example.com/b.yaml',
      ]);
      await subscription.cancel();
    });
  });

  test('destroy stops delivery and is safe to repeat', () async {
    await listen();

    linkManager.destroy();
    linkManager.destroy();
    await emit('flmeowpre://install-config?url=https://example.com/a.yaml');

    expect(linkManager.subscription, isNull);
    expect(received, isEmpty);
  });

  group('profileUrlFromQrCodes', () {
    test('accepts a bare url with surrounding whitespace', () {
      expect(
        profileUrlFromQrCodes([' https://example.com/sub?token=1\n']),
        'https://example.com/sub?token=1',
      );
    });

    test('unwraps the url of an install-config link for every scheme', () {
      for (final scheme in ['clash', 'clashmeta', 'flmeowpre']) {
        expect(
          profileUrlFromQrCodes([
            '$scheme://install-config?url=https%3A%2F%2Fexample.com%2Fa.yaml',
          ]),
          'https://example.com/a.yaml',
        );
      }
    });

    test('rejects codes that carry no profile url', () {
      expect(
        profileUrlFromQrCodes([
          null,
          '',
          'plain text',
          'https://',
          'clash://install-config?url=not-a-url',
          'clash://open-profile?url=https://example.com/a.yaml',
          'other://install-config?url=https://example.com/a.yaml',
        ]),
        isNull,
      );
    });

    test('accepts a proxy share link', () {
      expect(
        profileUrlFromQrCodes([
          'plain text',
          'vmess://eyJhZGQiOiIxLjIuMy40In0=',
        ]),
        'vmess://eyJhZGQiOiIxLjIuMy40In0=',
      );
      expect(
        profileUrlFromQrCodes([
          'clash://install-config?url=${Uri.encodeQueryComponent('ss://abc@1.2.3.4:443#n')}',
        ]),
        'ss://abc@1.2.3.4:443#n',
      );
    });

    test('returns the first code that carries a profile url', () {
      expect(
        profileUrlFromQrCodes([
          'plain text',
          'flmeowpre://install-config?url=https://example.com/first.yaml',
          'https://example.com/second.yaml',
        ]),
        'https://example.com/first.yaml',
      );
    });
  });

  group('miaomiaowu login links', () {
    test('routes miaomiaowu://login links to onMeowLogin callback', () async {
      final logins = <MeowLoginLink>[];
      await linkManager.initAppLinksListen(
        received.add,
        onMeowLogin: logins.add,
      );

      await emit(
        'miaomiaowu://login?host=https%3A%2F%2Fpanel.example.com&code=one-time-123',
      );
      await emit('miaomiaowu://login?host=panel.example.com');
      await emit('miaomiaowu://other?host=panel.example.com&code=abc');

      expect(received, isEmpty);
      expect(logins, [
        (host: 'https://panel.example.com', code: 'one-time-123'),
      ]);
    });

    test('extracts valid login QR codes and rejects control characters', () {
      expect(
        meowLoginUriFromQrCodes([
          null,
          'https://example.com/sub',
          'miaomiaowu://login?host=panel.example.com&code=abc\x07',
          'miaomiaowu://login?host=panel.example.com&code=valid42',
        ]),
        'miaomiaowu://login?host=panel.example.com&code=valid42',
      );
    });
  });
}
