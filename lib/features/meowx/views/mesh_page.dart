import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account/account_store.dart';
import '../mesh/mesh_config.dart';
import '../mesh/mesh_controller.dart';
import '../panel/models.dart';
import '../strings.dart';
import 'panel_account_page.dart';

class MeowMeshPage extends ConsumerStatefulWidget {
  const MeowMeshPage({super.key});

  @override
  ConsumerState<MeowMeshPage> createState() => _MeowMeshPageState();
}

class _MeowMeshPageState extends ConsumerState<MeowMeshPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      unawaited(ref.read(meowMeshProvider.notifier).refreshStatus());
    });
  }

  Future<void> _toggle(bool enabled) async {
    final ok = await ref.read(meowMeshProvider.notifier).setEnabled(enabled);
    if (!mounted || ok) {
      return;
    }
    final message = ref.read(meowMeshProvider).message;
    if (message != null && message.isNotEmpty) {
      dialogs.showBanner(message, level: BannerLevel.error);
    }
  }

  Future<void> _saveHostname(String raw) async {
    final s = MeowStrings.of(context);
    final err = await ref
        .read(meowMeshProvider.notifier)
        .updateCustomHostname(raw);
    if (!mounted) {
      return;
    }
    if (err != null) {
      dialogs.showBanner(err, level: BannerLevel.error);
    } else {
      dialogs.showBanner(s.deviceNameUpdated, level: BannerLevel.success);
    }
  }

  Future<void> _confirmLeave() async {
    final s = MeowStrings.of(context);
    final confirmed = await dialogs.showMessage(
      title: s.leaveMesh,
      message: TextSpan(text: s.leaveMeshConfirm),
      confirmText: s.confirm,
      cancelText: s.cancel,
      destructive: true,
    );
    if (!mounted || confirmed != true) {
      return;
    }
    await ref.read(meowMeshProvider.notifier).leaveMesh();
    if (!mounted) {
      return;
    }
    final err = ref.read(meowMeshProvider).message;
    if (err != null && ref.read(meowMeshProvider).status == MeowMeshPhase.error) {
      dialogs.showBanner(err, level: BannerLevel.error);
    } else {
      dialogs.showBanner(s.leftMeshBanner, level: BannerLevel.info);
    }
  }

  Future<void> _copyValue(String value) async {
    if (value.isEmpty) {
      return;
    }
    final s = MeowStrings.of(context);
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      dialogs.showBanner(s.copiedText(value), level: BannerLevel.info);
    }
  }

  String _phaseText(MeowStrings s, MeowMeshUiState mesh, MeowSettings set) {
    return switch (mesh.status) {
      MeowMeshPhase.off => s.meshOff,
      MeowMeshPhase.idle => s.meshIdle,
      MeowMeshPhase.enrolling => s.meshEnrolling,
      MeowMeshPhase.connecting => s.meshConnecting,
      MeowMeshPhase.connected => s.meshConnectedCount(
        mesh.onlineOthers(set.meshNodeId),
      ),
      MeowMeshPhase.error => mesh.message ?? s.meshError,
    };
  }

  Widget _statusDot(Color color) {
    return SizedBox.square(
      dimension: 24,
      child: Center(
        child: SizedBox.square(
          dimension: 10,
          child: DecoratedBox(
            decoration: ShapeDecoration(color: color, shape: AppShape.circle),
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceRow(
    BuildContext context,
    MeowStrings s,
    MeshDevice device,
    MeowMeshUiState meshState, {
    required bool isSelf,
    bool showOwner = false,
  }) {
    final colorScheme = context.colorScheme;
    final peer = isSelf ? null : meshState.pathOf(device);
    final details = <String>[];
    if (device.isSiteRouter) {
      details.add(s.siteRouter);
    } else {
      if (device.ipv4.isNotEmpty) {
        details.add(device.ipv4);
      }
      if (peer != null) {
        details.add(peer.pathText);
      } else {
        details.add(device.online ? s.online : s.offline);
      }
    }
    if (showOwner && device.username.isNotEmpty) {
      details.add(device.username);
    }
    if (device.routes.isNotEmpty) {
      details.add(device.routes.join(', '));
    }
    final copyTarget = device.ipv4.isNotEmpty ? device.ipv4 : device.dnsName;
    return ListItem(
      leading: _statusDot(
        device.online ? colorScheme.success : colorScheme.outline,
      ),
      title: Text(
        isSelf ? '${device.name} (${s.thisDevice})' : device.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: details.isEmpty ? null : Text(details.join(' · ')),
      trailing: copyTarget.isEmpty
          ? null
          : const GlyphIcon(AppGlyphs.copy, size: 18),
      onTap: copyTarget.isEmpty
          ? null
          : () {
              unawaited(_copyValue(copyTarget));
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = MeowStrings.of(context);
    final settings = ref.watch(meowSettingsProvider);
    final meshState = ref.watch(meowMeshProvider);
    final loggedIn = settings.account.isLoggedIn;
    final colorScheme = context.colorScheme;

    final autoName = meshState.autoHostname.isNotEmpty
        ? meshState.autoHostname
        : settings.meshAutoHostname;
    final effectiveName = meshEffectiveHostname(
      custom: settings.meshCustomHostname,
      auto: autoName.isNotEmpty ? autoName : 'meowx',
    );
    final dnsPreview = meshDnsName(effectiveName, settings.meshMagicDns);
    final selfIp = meshState.selfAddress(settings.meshNodeId);
    final selfId = meshState.stateNodeId ?? settings.meshNodeId;
    final scopeText = meshAccessScopeText(meshState.accessScope, isZh: s.isZh);
    final showStatusSection =
        settings.meshEnabled ||
        meshState.runtime != null ||
        meshState.joinedAdmin.isNotEmpty ||
        scopeText != null;

    return Scaffold(
      title: s.meshTitle,
      isLoading: meshState.busy,
      actions: [
        IconButton(
          tooltip: s.refresh,
          onPressed: meshState.busy
              ? null
              : () {
                  unawaited(ref.read(meowMeshProvider.notifier).refreshStatus());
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
          if (meshState.status == MeowMeshPhase.error &&
              meshState.message != null)
            ErrorBanner(message: meshState.message),
          if (!loggedIn && !settings.meshEnabled)
            generateSection(
              items: [
                ListItem.open(
                  leading: const GlyphIcon(AppGlyphs.account),
                  title: Text(s.signInNow),
                  subtitle: Text(s.loginRequiredForMesh),
                  widget: const MeowPanelAccountPage(),
                ),
              ],
            ),
          generateSection(
            title: s.meshTitle,
            footer: s.tunTip,
            items: [
              ListItem.toggle(
                leading: const GlyphIcon(AppGlyphs.connections),
                title: Text(s.enableMesh),
                subtitle: Text(_phaseText(s, meshState, settings)),
                value: settings.meshEnabled,
                onChanged:
                    meshState.busy || (!loggedIn && !settings.meshEnabled)
                    ? null
                    : (value) {
                        unawaited(_toggle(value));
                      },
              ),
              ListItem.input(
                leading: const GlyphIcon(AppGlyphs.edit),
                title: Text(s.deviceName),
                subtitle: Text(
                  settings.meshCustomHostname.isEmpty
                      ? '${s.autoHostname} · $dnsPreview'
                      : dnsPreview,
                ),
                dialogTitle: s.deviceName,
                value: settings.meshCustomHostname,
                resetValue: '',
                maxLength: 63,
                validator: (value) =>
                    parseMeshCustomHostname(value ?? '').error,
                onChanged: (value) {
                  if (value != null) {
                    unawaited(_saveHostname(value));
                  }
                },
              ),
            ],
          ),
          if (showStatusSection)
            generateSection(
              title: s.meshStatus,
              items: [
                if (selfIp.isNotEmpty)
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.checkCircle),
                    title: Text(s.localIp),
                    subtitle: Text(selfIp),
                    trailing: const GlyphIcon(AppGlyphs.copy, size: 18),
                    onTap: () {
                      unawaited(_copyValue(selfIp));
                    },
                  ),
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.dns),
                  title: Text(s.magicDns),
                  subtitle: Text(
                    settings.meshMagicDns.isNotEmpty
                        ? settings.meshMagicDns
                        : meshDefaultMagicDns,
                  ),
                ),
                if (meshState.runtime != null)
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.info),
                    title: Text(s.engineState),
                    subtitle: Text(meshState.runtime!.stateText),
                  ),
                if (meshState.joinedAdmin.isNotEmpty)
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.account),
                    title: Text(s.joinedAdminLabel(meshState.joinedAdmin)),
                  ),
                if (scopeText != null)
                  ListItem(
                    title: Text(s.accessScope),
                    subtitle: Text(scopeText),
                  ),
                if (meshState.deviceLimit != null)
                  ListItem(
                    title: Text(s.deviceLimit),
                    subtitle: Text(
                      meshDeviceLimitText(
                        meshState.deviceLimit!,
                        isZh: s.isZh,
                      ),
                    ),
                  ),
              ],
            ),
          if (meshState.sites.isNotEmpty || settings.meshSites.isNotEmpty)
            generateSection(
              title: s.activeSites,
              items: [
                if (meshState.sites.isNotEmpty)
                  for (final site in meshState.sites)
                    ListItem(
                      title: Text(site.advertised),
                      subtitle: site.mapped
                          ? Text('${s.mappedSite} (${site.original})')
                          : null,
                    )
                else
                  for (final cidr in settings.meshSites)
                    ListItem(title: Text(cidr)),
              ],
            ),
          if (loggedIn || meshState.devices.isNotEmpty)
            generateSection(
              title: s.myDevices,
              items: meshState.devices.isEmpty
                  ? [ListItem(title: Text(s.noDevices))]
                  : [
                      for (final device in meshState.devices)
                        _buildDeviceRow(
                          context,
                          s,
                          device,
                          meshState,
                          isSelf: selfId != null && device.id == selfId,
                        ),
                    ],
            ),
          if (meshState.sharedDevices.isNotEmpty)
            generateSection(
              title: s.sharedDevices,
              items: [
                for (final device in meshState.sharedDevices)
                  _buildDeviceRow(
                    context,
                    s,
                    device,
                    meshState,
                    isSelf: false,
                    showOwner: true,
                  ),
              ],
            ),
          if (settings.meshEnabled || settings.meshNodeId != null)
            generateSection(
              last: true,
              items: [
                ListItem(
                  title: Text(
                    s.leaveMesh,
                    style: AppTextStyle.body
                        .of(context)
                        .copyWith(color: colorScheme.destructive),
                  ),
                  onTap: meshState.busy
                      ? null
                      : () {
                          unawaited(_confirmLeave());
                        },
                ),
              ],
            ),
        ],
      ),
    );
  }
}
