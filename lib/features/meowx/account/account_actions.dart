import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../mesh/mesh_controller.dart';
import '../panel/client.dart';
import '../panel/models.dart';
import 'account_store.dart';

class MeowAccountState {
  const MeowAccountState({
    this.remoteSubs = const AsyncValue.data([]),
    this.importingSubName,
    this.busy = false,
  });

  final AsyncValue<List<RemoteSubscription>> remoteSubs;
  final String? importingSubName;
  final bool busy;

  MeowAccountState copyWith({
    AsyncValue<List<RemoteSubscription>>? remoteSubs,
    String? importingSubName,
    bool clearImportingSubName = false,
    bool? busy,
  }) {
    return MeowAccountState(
      remoteSubs: remoteSubs ?? this.remoteSubs,
      importingSubName: clearImportingSubName
          ? null
          : (importingSubName ?? this.importingSubName),
      busy: busy ?? this.busy,
    );
  }
}

class MeowAccountController extends Notifier<MeowAccountState> {
  @override
  MeowAccountState build() => const MeowAccountState();

  MeowAccount get _account => ref.read(meowSettingsProvider).account;

  PanelClient _client([String? host]) {
    final target = host ?? _account.host;
    if (target.isEmpty) {
      throw const PanelException('尚未设置主控地址');
    }
    final normalized = PanelClient.normalizeBase(target);
    if (normalized == _account.host) {
      return ref.read(panelClientProvider) ?? PanelClient(normalized);
    }
    return PanelClient(normalized);
  }

  Future<void> _storeLogin(String base, LoginSuccess ok) async {
    await ref
        .read(meowSettingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            account: s.account.copyWith(
              host: base,
              token: ok.token,
              nickname: ok.nickname,
              avatarUrl: ok.avatarUrl,
            ),
          ),
        );
  }

  Future<LoginResult> login({
    required String host,
    required String username,
    required String password,
  }) async {
    state = state.copyWith(busy: true);
    try {
      final client = _client(host);
      final result = await client.login(username: username, password: password);
      if (result is LoginSuccess) {
        await _storeLogin(client.base, result);
        unawaited(refreshSubscriptions());
        unawaited(ref.read(meowMeshProvider.notifier).refreshPanelStatus());
      } else if (result is LoginNeeds2FA) {
        await ref
            .read(meowSettingsProvider.notifier)
            .update(
              (s) => s.copyWith(account: s.account.copyWith(host: client.base)),
            );
      }
      return result;
    } finally {
      if (ref.mounted) {
        state = state.copyWith(busy: false);
      }
    }
  }

  Future<LoginResult> complete2fa({
    required String twoFactorToken,
    required String code,
    bool recovery = false,
  }) async {
    state = state.copyWith(busy: true);
    try {
      final client = _client();
      final result = recovery
          ? await client.loginRecovery(
              twoFactorToken: twoFactorToken,
              recoveryCode: code,
            )
          : await client.login2fa(twoFactorToken: twoFactorToken, code: code);
      if (result is LoginSuccess) {
        await _storeLogin(client.base, result);
        unawaited(refreshSubscriptions());
        unawaited(ref.read(meowMeshProvider.notifier).refreshPanelStatus());
      }
      return result;
    } finally {
      if (ref.mounted) {
        state = state.copyWith(busy: false);
      }
    }
  }

  Future<void> logout() async {
    state = state.copyWith(busy: true);
    try {
      final panelHost = Uri.tryParse(_account.host)?.host.toLowerCase() ?? '';
      if (panelHost.isNotEmpty) {
        final profiles = ref.read(profilesProvider);
        final owned = profiles
            .where(
              (p) =>
                  p.url.isNotEmpty &&
                  Uri.tryParse(p.url)?.host.toLowerCase() == panelHost,
            )
            .toList();
        for (final profile in owned) {
          await ref
              .read(profilesActionProvider.notifier)
              .deleteProfile(profile.id);
        }
      }
      await ref
          .read(meowSettingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              account: s.account.copyWith(
                token: '',
                nickname: '',
                avatarUrl: '',
              ),
            ),
          );
      if (ref.mounted) {
        state = state.copyWith(
          remoteSubs: const AsyncValue.data([]),
          clearImportingSubName: true,
        );
      }
      await ref.read(meowMeshProvider.notifier).onAccountLoggedOut();
    } finally {
      if (ref.mounted) {
        state = state.copyWith(busy: false);
      }
    }
  }

  Future<void> sessionExpired() async {
    if (_account.token.isEmpty) {
      return;
    }
    commonPrint.log('MeowX session expired: panel rejected the token');
    await ref
        .read(meowSettingsProvider.notifier)
        .update((s) => s.copyWith(account: s.account.copyWith(token: '')));
    if (ref.mounted) {
      state = state.copyWith(remoteSubs: const AsyncValue.data([]));
    }
  }

  Future<void> refreshProfile() async {
    final token = _account.token;
    if (token.isEmpty) {
      return;
    }
    try {
      final info = await _client().profile(token);
      final current = _account;
      if (current.token != token) {
        return;
      }
      if (info.nickname == current.nickname &&
          info.avatarUrl == current.avatarUrl) {
        return;
      }
      await ref
          .read(meowSettingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              account: s.account.copyWith(
                nickname: info.nickname,
                avatarUrl: info.avatarUrl,
              ),
            ),
          );
    } catch (error) {
      commonPrint.log('MeowX refreshProfile failed: $error');
      if (isUnauthorizedError(error) && _account.token == token) {
        await sessionExpired();
      }
    }
  }

  Future<void> refreshSubscriptions() async {
    final token = _account.token;
    if (token.isEmpty) {
      state = state.copyWith(remoteSubs: const AsyncValue.data([]));
      return;
    }
    state = state.copyWith(remoteSubs: const AsyncValue.loading());
    try {
      final list = await _client().subscriptions(token);
      if (!ref.mounted || _account.token != token) {
        return;
      }
      state = state.copyWith(remoteSubs: AsyncValue.data(list));
      unawaited(refreshProfile());
    } catch (error, stackTrace) {
      commonPrint.log('MeowX refreshSubscriptions failed: $error');
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(remoteSubs: AsyncValue.error(error, stackTrace));
      if (isUnauthorizedError(error) && _account.token == token) {
        await sessionExpired();
      }
    }
  }

  Future<void> importSubscription(RemoteSubscription sub) async {
    final token = _account.token;
    if (token.isEmpty) {
      throw const PanelException('请先登录');
    }
    state = state.copyWith(importingSubName: sub.name);
    try {
      final client = _client();
      final subToken = await client.subscriptionToken(token);
      final url = sub.downloadUrl(client.base, subscriptionToken: subToken);
      final core = ref.read(coreHandlerProvider);
      final existing = ref
          .read(profilesProvider)
          .firstWhereOrNull((profile) => profile.url == url);
      final Profile saved;
      if (existing != null) {
        final target = existing.copyWith(
          label: existing.label.isNotEmpty ? existing.label : sub.name,
        );
        saved = await target.update(
          validate: (path, key) => core.validateProfile(path, key),
        );
      } else {
        saved = await Profile.normal(
          url: url,
          label: sub.name,
        ).update(validate: (path, key) => core.validateProfile(path, key));
      }
      ref.read(profilesProvider.notifier).put(saved);
      ref.read(currentProfileIdProvider.notifier).value = saved.id;
      await ref.read(setupActionProvider.notifier).applyProfile(force: true);
    } catch (error) {
      if (isUnauthorizedError(error) && _account.token == token) {
        await sessionExpired();
      }
      rethrow;
    } finally {
      if (ref.mounted) {
        state = state.copyWith(clearImportingSubName: true);
      }
    }
  }
}

final meowAccountProvider =
    NotifierProvider<MeowAccountController, MeowAccountState>(
      MeowAccountController.new,
    );
