import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/print.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../panel/client.dart';
import '../panel/models.dart';

const meowSettingsStorageKey = 'flmeow.meowx_settings.v1';

class MeowSettings {
  const MeowSettings({
    this.account = const MeowAccount(),
    this.useMeowxUa = true,
  });

  final MeowAccount account;
  final bool useMeowxUa;

  MeowSettings copyWith({MeowAccount? account, bool? useMeowxUa}) {
    return MeowSettings(
      account: account ?? this.account,
      useMeowxUa: useMeowxUa ?? this.useMeowxUa,
    );
  }

  Map<String, dynamic> toJson() => {
    'account': account.toJson(),
    'useMeowxUa': useMeowxUa,
  };

  factory MeowSettings.fromJson(Map<String, dynamic> json) {
    final rawAccount = json['account'];
    return MeowSettings(
      account: rawAccount is Map
          ? MeowAccount.fromJson(rawAccount.cast<String, dynamic>())
          : const MeowAccount(),
      useMeowxUa: json['useMeowxUa'] is bool
          ? json['useMeowxUa'] as bool
          : true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MeowSettings &&
      other.account == account &&
      other.useMeowxUa == useMeowxUa;

  @override
  int get hashCode => Object.hash(account, useMeowxUa);
}

class MeowSettingsNotifier extends Notifier<MeowSettings> {
  Future<void>? _loadFuture;
  bool _dirty = false;

  @override
  MeowSettings build() {
    unawaited(load());
    return const MeowSettings();
  }

  Future<void> load() => _loadFuture ??= _readFromPrefs();

  Future<void> _readFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(meowSettingsStorageKey);
      if (raw == null || raw.isEmpty || _dirty || !ref.mounted) {
        return;
      }
      final decoded = json.decode(raw);
      if (decoded is Map) {
        state = MeowSettings.fromJson(decoded.cast<String, dynamic>());
      }
    } catch (error) {
      commonPrint.log('MeowX settings load failed: $error');
    }
  }

  Future<void> update(
    MeowSettings Function(MeowSettings current) updater,
  ) async {
    _dirty = true;
    final next = updater(state);
    if (next == state) {
      return;
    }
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(meowSettingsStorageKey, json.encode(next.toJson()));
    } catch (error) {
      commonPrint.log('MeowX settings save failed: $error');
    }
  }
}

final meowSettingsProvider =
    NotifierProvider<MeowSettingsNotifier, MeowSettings>(
      MeowSettingsNotifier.new,
    );

final panelClientProvider = Provider<PanelClient?>((ref) {
  final host = ref.watch(meowSettingsProvider.select((s) => s.account.host));
  return host.isEmpty ? null : PanelClient(host);
});

final isMeowLoggedInProvider = Provider<bool>(
  (ref) => ref.watch(meowSettingsProvider.select((s) => s.account.isLoggedIn)),
);

final isMeowSessionExpiredProvider = Provider<bool>(
  (ref) =>
      ref.watch(meowSettingsProvider.select((s) => s.account.isSessionExpired)),
);
