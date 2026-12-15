import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/subscription_headers.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account/account_store.dart';
import '../panel/client.dart';
import '../panel/models.dart';

typedef MeowMeshConfirm =
    Future<bool> Function(MeshState? state, bool disabling, bool identity);

/// 喵窝 rides the upstream tailnet: the panel hands out a Headscale control
/// URL and a one-time key, and the Tailscale settings take it from there.
class MeowMeshController extends Notifier<bool> {
  @override
  bool build() => false;

  Future<void> setEnabled(
    bool value, {
    required MeowMeshConfirm confirm,
  }) async {
    if (state) {
      return;
    }
    state = true;
    try {
      if (!value) {
        await _update((t) => t.copyWith(enable: false), confirm);
        return;
      }
      final account = ref.read(meowSettingsProvider).account;
      if (!account.isLoggedIn) {
        throw const PanelException('请先登录');
      }
      final client = ref.read(panelClientProvider) ?? PanelClient(account.host);
      final status = await client.meshStatus(account.token);
      if (!status.available) {
        throw PanelException(
          status.message.isNotEmpty ? status.message : status.reason,
        );
      }
      final current = ref.read(tailscaleSettingProvider);
      final hostname = current.hostname.isNotEmpty
          ? current.hostname
          : await ref.read(tailnetDefaultHostnameProvider.future);
      final enrollment = await client.meshEnroll(
        account.token,
        hostname: hostname,
        os: meowMeshOsName(),
        version: meowxCompatVersion,
      );
      final controlUrl = enrollment.controlUrl.isNotEmpty
          ? enrollment.controlUrl
          : status.controlUrl;
      if (controlUrl.isEmpty) {
        throw const PanelException('主控没有给出喵窝控制地址');
      }
      await _update(
        (t) => t.copyWith(
          enable: true,
          controlUrl: controlUrl,
          authKey: enrollment.authKey,
        ),
        confirm,
      );
    } finally {
      if (ref.mounted) {
        state = false;
      }
    }
  }

  Future<void> _update(
    Tailscale Function(Tailscale) edit,
    MeowMeshConfirm confirm,
  ) {
    return ref
        .read(setupActionProvider.notifier)
        .updateTailnet(
          (t) => (t.enable, t.controlUrl, t.authKey),
          edit,
          confirm: confirm,
        );
  }
}

String meowMeshOsName() {
  if (Platform.isAndroid) {
    return 'Android';
  }
  if (Platform.isMacOS) {
    return 'macOS';
  }
  if (Platform.isLinux) {
    return 'Linux';
  }
  return 'Windows';
}

final meowMeshProvider = NotifierProvider<MeowMeshController, bool>(
  MeowMeshController.new,
);
