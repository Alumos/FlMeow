import 'dart:async';

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account/account_store.dart';
import '../mesh/mesh_controller.dart';
import '../strings.dart';
import 'mesh_page.dart';
import 'panel_account_page.dart';

class MeowPanelEntry extends ConsumerWidget {
  const MeowPanelEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MeowStrings.of(context);
    final account = ref.watch(
      meowSettingsProvider.select((state) => state.account),
    );
    final subtitle = account.isLoggedIn
        ? (account.nickname.isNotEmpty ? account.nickname : s.signedIn)
        : (account.isSessionExpired ? s.sessionExpired : s.notSignedIn);
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.account),
      title: Text(s.panelTitle),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      widget: const MeowPanelAccountPage(),
    );
  }
}

class MeowMeshEntry extends ConsumerWidget {
  const MeowMeshEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MeowStrings.of(context);
    final settings = ref.watch(meowSettingsProvider);
    final mesh = ref.watch(meowMeshProvider);
    final selfIp = mesh.selfAddress(settings.meshNodeId);
    final subtitle = switch (mesh.status) {
      MeowMeshPhase.off => s.meshOff,
      MeowMeshPhase.idle => s.meshIdle,
      MeowMeshPhase.enrolling => s.meshEnrolling,
      MeowMeshPhase.connecting => s.meshConnecting,
      MeowMeshPhase.connected =>
        selfIp.isNotEmpty ? '${s.meshConnected} · $selfIp' : s.meshConnected,
      MeowMeshPhase.error => mesh.message ?? s.meshError,
    };
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.connections),
      title: Text(s.meshTitle),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      widget: const MeowMeshPage(),
    );
  }
}

PopupMenuItem buildMeowPanelProfileMenuItem(BuildContext context) {
  final s = MeowStrings.of(context);
  return PopupMenuItem(
    glyph: AppGlyphs.account,
    label: s.importFromPanel,
    onPressed: () {
      unawaited(pushNestedPage(context, const MeowPanelAccountPage()));
    },
  );
}
