import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/print.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../panel/client.dart';
import '../panel/models.dart';

const meowSettingsStorageKey = 'flmeow.meowx_settings.v1';

const _listEquality = ListEquality<String>();

enum DelayTestMode { http, tcp }

class MeowSettings {
  const MeowSettings({
    this.account = const MeowAccount(),
    this.meshEnabled = false,
    this.meshControlUrl = '',
    this.meshMagicDns = '',
    this.meshSites = const [],
    this.meshCustomHostname = '',
    this.meshAutoHostname = '',
    this.meshNodeId,
    this.stripSubscriptionTailscale = false,
    this.useMeowxUa = true,
    this.delayTestMode = DelayTestMode.http,
  });

  final MeowAccount account;
  final bool meshEnabled;
  final String meshControlUrl;
  final String meshMagicDns;
  final List<String> meshSites;
  final String meshCustomHostname;
  final String meshAutoHostname;
  final int? meshNodeId;
  final bool stripSubscriptionTailscale;
  final bool useMeowxUa;
  final DelayTestMode delayTestMode;

  MeowSettings copyWith({
    MeowAccount? account,
    bool? meshEnabled,
    String? meshControlUrl,
    String? meshMagicDns,
    List<String>? meshSites,
    String? meshCustomHostname,
    String? meshAutoHostname,
    int? meshNodeId,
    bool clearMeshNodeId = false,
    bool? stripSubscriptionTailscale,
    bool? useMeowxUa,
    DelayTestMode? delayTestMode,
  }) {
    return MeowSettings(
      account: account ?? this.account,
      meshEnabled: meshEnabled ?? this.meshEnabled,
      meshControlUrl: meshControlUrl ?? this.meshControlUrl,
      meshMagicDns: meshMagicDns ?? this.meshMagicDns,
      meshSites: meshSites ?? this.meshSites,
      meshCustomHostname: meshCustomHostname ?? this.meshCustomHostname,
      meshAutoHostname: meshAutoHostname ?? this.meshAutoHostname,
      meshNodeId: clearMeshNodeId ? null : (meshNodeId ?? this.meshNodeId),
      stripSubscriptionTailscale:
          stripSubscriptionTailscale ?? this.stripSubscriptionTailscale,
      useMeowxUa: useMeowxUa ?? this.useMeowxUa,
      delayTestMode: delayTestMode ?? this.delayTestMode,
    );
  }

  Map<String, dynamic> toJson() => {
    'account': account.toJson(),
    'meshEnabled': meshEnabled,
    'meshControlUrl': meshControlUrl,
    'meshMagicDns': meshMagicDns,
    'meshSites': meshSites,
    'meshCustomHostname': meshCustomHostname,
    'meshAutoHostname': meshAutoHostname,
    'meshNodeId': meshNodeId,
    'stripSubscriptionTailscale': stripSubscriptionTailscale,
    'useMeowxUa': useMeowxUa,
    'delayTestMode': delayTestMode.name,
  };

  factory MeowSettings.fromJson(Map<String, dynamic> json) {
    final rawAccount = json['account'];
    final rawSites = json['meshSites'];
    final rawNodeId = json['meshNodeId'];
    final rawDelayTestMode = json['delayTestMode']?.toString();
    return MeowSettings(
      account: rawAccount is Map
          ? MeowAccount.fromJson(rawAccount.cast<String, dynamic>())
          : const MeowAccount(),
      meshEnabled: json['meshEnabled'] == true,
      meshControlUrl: json['meshControlUrl']?.toString() ?? '',
      meshMagicDns: json['meshMagicDns']?.toString() ?? '',
      meshSites: rawSites is List
          ? [for (final item in rawSites) item.toString()]
          : const [],
      meshCustomHostname: json['meshCustomHostname']?.toString() ?? '',
      meshAutoHostname: json['meshAutoHostname']?.toString() ?? '',
      meshNodeId: switch (rawNodeId) {
        int i => i,
        num n => n.toInt(),
        String s => int.tryParse(s),
        _ => null,
      },
      stripSubscriptionTailscale: json['stripSubscriptionTailscale'] == true,
      useMeowxUa: json['useMeowxUa'] is bool
          ? json['useMeowxUa'] as bool
          : true,
      delayTestMode: rawDelayTestMode == DelayTestMode.tcp.name
          ? DelayTestMode.tcp
          : DelayTestMode.http,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MeowSettings &&
      other.account == account &&
      other.meshEnabled == meshEnabled &&
      other.meshControlUrl == meshControlUrl &&
      other.meshMagicDns == meshMagicDns &&
      _listEquality.equals(other.meshSites, meshSites) &&
      other.meshCustomHostname == meshCustomHostname &&
      other.meshAutoHostname == meshAutoHostname &&
      other.meshNodeId == meshNodeId &&
      other.stripSubscriptionTailscale == stripSubscriptionTailscale &&
      other.useMeowxUa == useMeowxUa &&
      other.delayTestMode == delayTestMode;

  @override
  int get hashCode => Object.hash(
    account,
    meshEnabled,
    meshControlUrl,
    meshMagicDns,
    _listEquality.hash(meshSites),
    meshCustomHostname,
    meshAutoHostname,
    meshNodeId,
    stripSubscriptionTailscale,
    useMeowxUa,
    delayTestMode,
  );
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
