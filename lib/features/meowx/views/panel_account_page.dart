import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account/account_actions.dart';
import '../account/account_store.dart';
import '../mesh/mesh_join.dart';
import '../panel/models.dart';
import '../strings.dart';
import 'panel_login_page.dart';

class MeowPanelAccountPage extends ConsumerStatefulWidget {
  const MeowPanelAccountPage({super.key});

  @override
  ConsumerState<MeowPanelAccountPage> createState() =>
      _MeowPanelAccountPageState();
}

class _MeowPanelAccountPageState extends ConsumerState<MeowPanelAccountPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      unawaited(_bootstrap());
    });
  }

  Future<void> _bootstrap() async {
    await ref.read(meowSettingsProvider.notifier).load();
    if (!mounted) {
      return;
    }
    if (ref.read(isMeowLoggedInProvider)) {
      final subs = ref.read(meowAccountProvider).remoteSubs;
      if (subs.value?.isEmpty ?? true) {
        unawaited(
          ref.read(meowAccountProvider.notifier).refreshSubscriptions(),
        );
      }
    }
  }

  Future<void> _refreshAll() async {
    await ref.read(meowAccountProvider.notifier).refreshSubscriptions();
  }

  Future<void> _confirmLogout() async {
    final s = MeowStrings.of(context);
    final confirmed = await dialogs.showMessage(
      title: s.signOut,
      message: TextSpan(text: s.signOutConfirm),
      confirmText: s.signOut,
      cancelText: s.cancel,
      destructive: true,
    );
    if (!mounted || confirmed != true) {
      return;
    }
    try {
      await ref.read(meowAccountProvider.notifier).logout();
      if (mounted) {
        dialogs.showBanner(s.signedOutBanner, level: BannerLevel.info);
      }
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(error.toString(), level: BannerLevel.error);
      }
    }
  }

  Future<void> _importSubscription(RemoteSubscription sub) async {
    final s = MeowStrings.of(context);
    try {
      await ref.read(meowAccountProvider.notifier).importSubscription(sub);
      if (mounted) {
        dialogs.showBanner(
          s.importSuccess(sub.name),
          level: BannerLevel.success,
        );
      }
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(error.toString(), level: BannerLevel.error);
      }
    }
  }

  Future<void> _toggleMesh(bool value) async {
    try {
      await ref
          .read(meowMeshProvider.notifier)
          .setEnabled(value, confirm: _confirmMesh);
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(error.toString(), level: BannerLevel.error);
      }
      if (isUnauthorizedError(error)) {
        await ref.read(meowAccountProvider.notifier).sessionExpired();
      }
    }
  }

  /// The same question the Tailscale settings ask before they touch a node.
  Future<bool> _confirmMesh(
    MeshState? state,
    bool disabling,
    bool identity,
  ) async {
    if (!mounted) {
      return false;
    }
    final l = context.appLocalizations;
    final joining =
        state == MeshState.needsLogin ||
        state == MeshState.needsApproval ||
        state == MeshState.starting;
    final text = disabling
        ? l.tailnetStopTip
        : [
            if (joining)
              l.tailnetJoinAgain
            else if (state == MeshState.running)
              l.tailnetReconnectTip
            else
              l.tailnetMayInterrupt,
            if (identity && !joining) l.tailnetSignInAgain,
          ].join(' ');
    return await dialogs.showMessage(
          context: context,
          title: disabling ? l.tailnetTurnOff : l.tailnetChange,
          message: TextSpan(text: text),
          confirmText: disabling
              ? l.turnOff
              : state == MeshState.running
              ? l.tailnetReconnect
              : l.save,
          destructive: disabling,
        ) ==
        true;
  }

  String _subscriptionSubtitle(MeowStrings s, RemoteSubscription sub) {
    final parts = <String>[];
    if (sub.trafficUsed != null &&
        sub.trafficTotal != null &&
        sub.trafficTotal! > 0) {
      final used = sub.trafficUsed!.traffic;
      final total = sub.trafficTotal!.traffic;
      parts.add(
        s.trafficSummary(
          '${used.value}${used.unit}',
          '${total.value}${total.unit}',
        ),
      );
    }
    if (sub.expireAt != null) {
      parts.add(s.expiresOn(sub.expireAt!.show));
    }
    return parts.join(' · ');
  }

  Widget _buildSubscriptionsSection(
    MeowStrings s,
    MeowAccountState accountState,
    MeowSettings settings,
  ) {
    final localUrls = ref
        .watch(profilesProvider)
        .map((profile) => profile.url)
        .toList();
    final remoteSubs = accountState.remoteSubs;
    final items = remoteSubs.when<List<Widget>>(
      loading: () => [
        ListItem(
          leading: const ActivityIndicator(size: 20),
          title: Text(s.loadingSubscriptions),
        ),
      ],
      error: (error, _) => [
        ListItem(
          leading: GlyphIcon(AppGlyphs.error, color: context.colorScheme.error),
          title: Text(s.loadFailed),
          subtitle: Text(error.toString(), maxLines: 2),
          trailing: TonalButton(
            label: s.retry,
            onPressed: () {
              unawaited(_refreshAll());
            },
          ),
        ),
      ],
      data: (list) {
        if (list.isEmpty) {
          return [ListItem(title: Text(s.noSubscriptions))];
        }
        final missing = notDownloadedSubscriptions(
          remote: list,
          host: settings.account.host,
          localUrls: localUrls,
        );
        return [
          for (final sub in list)
            _buildSubRow(
              s,
              sub,
              imported: !missing.contains(sub),
              importingName: accountState.importingSubName,
            ),
        ];
      },
    );
    return generateSection(
      title: s.mySubscriptions,
      actions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: s.refresh,
          isLoading: remoteSubs.isLoading,
          onPressed: remoteSubs.isLoading
              ? null
              : () {
                  unawaited(_refreshAll());
                },
        ),
      ],
      items: items,
    );
  }

  Widget _buildSubRow(
    MeowStrings s,
    RemoteSubscription sub, {
    required bool imported,
    required String? importingName,
  }) {
    final subtitle = _subscriptionSubtitle(s, sub);
    final isImporting = importingName == sub.name;
    return ListItem(
      leading: const GlyphIcon(AppGlyphs.cloudDownload),
      title: Text(sub.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: isImporting
          ? const ActivityIndicator(size: 20)
          : TonalButton(
              label: imported ? s.updateSub : s.importSub,
              onPressed: importingName == null
                  ? () {
                      unawaited(_importSubscription(sub));
                    }
                  : null,
            ),
    );
  }

  Widget _buildOptionsSection(MeowStrings s, MeowSettings settings) {
    return generateSection(
      title: s.options,
      items: [
        ListItem.toggle(
          title: Text(s.useMeowxUa),
          subtitle: Text(s.useMeowxUaDesc),
          value: settings.useMeowxUa,
          onChanged: (value) {
            unawaited(
              ref
                  .read(meowSettingsProvider.notifier)
                  .update((current) => current.copyWith(useMeowxUa: value)),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = MeowStrings.of(context);
    final settings = ref.watch(meowSettingsProvider);
    final accountState = ref.watch(meowAccountProvider);
    final meshBusy = ref.watch(meowMeshProvider);
    final meshEnabled = ref.watch(
      tailscaleSettingProvider.select((state) => state.enable),
    );
    final meshPhase = ref.watch(tailnetPhaseProvider);
    final loggedIn = settings.account.isLoggedIn;
    final expired = settings.account.isSessionExpired;
    final loading =
        accountState.busy || accountState.remoteSubs.isLoading || meshBusy;

    return Scaffold(
      title: s.panelTitle,
      isLoading: loading,
      actions: [
        if (loggedIn)
          IconButton(
            tooltip: s.refresh,
            onPressed: loading
                ? null
                : () {
                    unawaited(_refreshAll());
                  },
            icon: const GlyphIcon(AppGlyphs.refresh),
          ),
      ],
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
          top: context.sectionsTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        children: [
          if (!loggedIn) ...[
            if (expired) ErrorBanner(message: s.sessionExpiredMessage),
            const MeowPanelLoginForm(),
            _buildOptionsSection(s, settings),
          ] else ...[
            generateSection(
              title: s.accountSection,
              items: [
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.account),
                  title: Text(
                    settings.account.nickname.isNotEmpty
                        ? settings.account.nickname
                        : s.signedIn,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    settings.account.host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: TonalButton(
                    label: s.signOut,
                    onPressed: accountState.busy
                        ? null
                        : () {
                            unawaited(_confirmLogout());
                          },
                  ),
                ),
              ],
            ),
            _buildSubscriptionsSection(s, accountState, settings),
            generateSection(
              title: s.meshTitle,
              items: [
                ListItem.toggle(
                  leading: const GlyphIcon(AppGlyphs.connections),
                  title: Text(s.enableMesh),
                  subtitle: Text(meshPhase.label),
                  value: meshEnabled,
                  onChanged: meshBusy
                      ? null
                      : (value) {
                          unawaited(_toggleMesh(value));
                        },
                ),
                ListItem.open(
                  leading: const GlyphIcon(AppGlyphs.devices),
                  title: Text(s.manageMesh),
                  widget: const TailscaleView(),
                ),
              ],
            ),
            _buildOptionsSection(s, settings),
          ],
        ],
      ),
    );
  }
}
