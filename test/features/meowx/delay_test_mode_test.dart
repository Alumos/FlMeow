import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/meowx/account/account_store.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('MeowSettings persists delayTestMode with http default', () {
    const initial = MeowSettings();
    expect(initial.delayTestMode, DelayTestMode.http);

    final tcp = initial.copyWith(delayTestMode: DelayTestMode.tcp);
    expect(
      MeowSettings.fromJson(tcp.toJson()).delayTestMode,
      DelayTestMode.tcp,
    );
    expect(MeowSettings.fromJson(const {}).delayTestMode, DelayTestMode.http);
  });

  test('resolveDelayTestUrl pins tcp:// over group custom url', () {
    expect(
      resolveDelayTestUrl('https://group.test/204', tcpDelayTestUrl),
      tcpDelayTestUrl,
    );
    expect(
      resolveDelayTestUrl('https://group.test/204', defaultTestUrl),
      'https://group.test/204',
    );
    expect(resolveDelayTestUrl(null, defaultTestUrl), defaultTestUrl);
  });

  test(
    'realTestUrlProvider switches to tcp:// when TCP mode is selected',
    () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(realTestUrlProvider('https://group.test/204')),
      'https://group.test/204',
    );

    await container
        .read(meowSettingsProvider.notifier)
        .update((state) => state.copyWith(delayTestMode: DelayTestMode.tcp));

    expect(
      container.read(realTestUrlProvider('https://group.test/204')),
      tcpDelayTestUrl,
    );
    expect(container.read(realTestUrlProvider()), tcpDelayTestUrl);
  });
}
