import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../account/account_actions.dart';
import '../account/account_store.dart';
import '../config/subscription_headers.dart';
import '../panel/client.dart';
import '../panel/models.dart';
import 'mesh_config.dart';

enum MeowMeshPhase { off, idle, enrolling, connecting, connected, error }

class MeowMeshUiState {
  const MeowMeshUiState({
    this.status = MeowMeshPhase.off,
    this.message,
    this.runtime,
    this.devices = const [],
    this.sharedDevices = const [],
    this.sites = const [],
    this.joinedAdmin = '',
    this.accessScope = '',
    this.deviceLimit,
    this.panelAvailable = false,
    this.panelReason = '',
    this.autoHostname = '',
    this.busy = false,
    this.stateNodeId,
  });

  final MeowMeshPhase status;
  final String? message;
  final TailscaleRuntimeStatus? runtime;
  final List<MeshDevice> devices;
  final List<MeshDevice> sharedDevices;
  final List<MeshSite> sites;
  final String joinedAdmin;
  final String accessScope;
  final int? deviceLimit;
  final bool panelAvailable;
  final String panelReason;
  final String autoHostname;
  final bool busy;
  final int? stateNodeId;

  MeshDevice? selfDevice(int? fallbackId) {
    final id = stateNodeId ?? fallbackId;
    if (id == null) {
      return null;
    }
    return devices.firstWhereOrNull((device) => device.id == id);
  }

  String selfAddress(int? fallbackId) {
    final fromRuntime = runtime?.self?.addresses
        .where((addr) => !addr.contains(':'))
        .firstOrNull;
    return fromRuntime ?? selfDevice(fallbackId)?.ipv4 ?? '';
  }

  int onlineOthers(int? fallbackId) {
    final self = selfDevice(fallbackId);
    if (devices.isEmpty && runtime != null) {
      return runtime!.peers.where((peer) => peer.online).length;
    }
    return devices
        .where((device) => device.online && device.id != self?.id)
        .length;
  }

  TailscalePeer? pathOf(MeshDevice device) =>
      runtime?.peerFor(id: device.id, ip: device.ipv4);

  MeowMeshUiState copyWith({
    MeowMeshPhase? status,
    String? message,
    bool clearMessage = false,
    TailscaleRuntimeStatus? runtime,
    bool clearRuntime = false,
    List<MeshDevice>? devices,
    List<MeshDevice>? sharedDevices,
    List<MeshSite>? sites,
    String? joinedAdmin,
    String? accessScope,
    int? deviceLimit,
    bool clearDeviceLimit = false,
    bool? panelAvailable,
    String? panelReason,
    String? autoHostname,
    bool? busy,
    int? stateNodeId,
    bool clearStateNodeId = false,
  }) {
    return MeowMeshUiState(
      status: status ?? this.status,
      message: clearMessage ? null : (message ?? this.message),
      runtime: clearRuntime ? null : (runtime ?? this.runtime),
      devices: devices ?? this.devices,
      sharedDevices: sharedDevices ?? this.sharedDevices,
      sites: sites ?? this.sites,
      joinedAdmin: joinedAdmin ?? this.joinedAdmin,
      accessScope: accessScope ?? this.accessScope,
      deviceLimit: clearDeviceLimit ? null : (deviceLimit ?? this.deviceLimit),
      panelAvailable: panelAvailable ?? this.panelAvailable,
      panelReason: panelReason ?? this.panelReason,
      autoHostname: autoHostname ?? this.autoHostname,
      busy: busy ?? this.busy,
      stateNodeId: clearStateNodeId ? null : (stateNodeId ?? this.stateNodeId),
    );
  }
}

class MeowMeshController extends Notifier<MeowMeshUiState> {
  static const _authKeyTtl = Duration(minutes: 9);
  static const _wakeDelay = Duration(seconds: 4);

  String? _authKey;
  DateTime? _authKeyAt;
  List<String> _localIPv4s = const [];
  Timer? _wakeTimer;
  Timer? _pollTimer;
  DateTime? _pollUntil;
  DateTime? _backoffUntil;
  int _backoffFailures = 0;

  @override
  MeowMeshUiState build() {
    ref.onDispose(_cancelTimers);
    ref.listen<bool>(isStartProvider, (prev, next) {
      final settings = ref.read(meowSettingsProvider);
      if (!settings.meshEnabled) {
        return;
      }
      if (next && prev != true) {
        unawaited(_refreshLocalIPv4s());
        _scheduleWake();
      } else if (!next && prev == true) {
        _cancelTimers();
        state = state.copyWith(
          status: MeowMeshPhase.idle,
          clearRuntime: true,
        );
      }
    });
    final settings = ref.read(meowSettingsProvider);
    final initialStatus = !settings.meshEnabled
        ? MeowMeshPhase.off
        : (ref.read(isStartProvider)
              ? MeowMeshPhase.connecting
              : MeowMeshPhase.idle);
    return MeowMeshUiState(
      status: initialStatus,
      autoHostname: settings.meshAutoHostname,
    );
  }

  List<String> get localIPv4s => _localIPv4s;

  String? get _validAuthKey {
    final at = _authKeyAt;
    if (_authKey == null ||
        at == null ||
        DateTime.now().difference(at) >= _authKeyTtl) {
      return null;
    }
    return _authKey;
  }

  bool get _inBackoff =>
      _backoffUntil != null && DateTime.now().isBefore(_backoffUntil!);

  void _setAuthKey(String? key) {
    _authKey = key;
    _authKeyAt = key == null ? null : DateTime.now();
  }

  void _cancelTimers() {
    _wakeTimer?.cancel();
    _wakeTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  List<String> tunRoutes() {
    final settings = ref.read(meowSettingsProvider);
    return meshTunRoutes(
      enabled: settings.meshEnabled,
      controlUrl: settings.meshControlUrl,
      sites: settings.meshSites,
      localIPv4s: _localIPv4s,
    );
  }

  Future<MeshInjection?> buildInjection() async {
    final settings = ref.read(meowSettingsProvider);
    if (!settings.meshEnabled || settings.meshControlUrl.isEmpty) {
      return null;
    }
    final stateNodeId = await _readStateNodeId();
    if (stateNodeId != null) {
      _setAuthKey(null);
      if (stateNodeId != settings.meshNodeId) {
        unawaited(
          ref
              .read(meowSettingsProvider.notifier)
              .update((s) => s.copyWith(meshNodeId: stateNodeId)),
        );
      }
    }
    final auto = settings.meshAutoHostname.isNotEmpty
        ? settings.meshAutoHostname
        : await _resolveAutoHostname();
    final hostname = meshEffectiveHostname(
      custom: settings.meshCustomHostname,
      auto: auto,
    );
    return MeshInjection(
      controlUrl: settings.meshControlUrl,
      hostname: hostname,
      magicDns: settings.meshMagicDns,
      sites: meshActiveSites(settings.meshSites, _localIPv4s),
      authKey: _validAuthKey,
    );
  }

  Future<void> refreshPanelStatus() async {
    final auto = await _resolveAutoHostname();
    if (ref.mounted && auto != state.autoHostname) {
      state = state.copyWith(autoHostname: auto);
    }
    final settings = ref.read(meowSettingsProvider);
    final token = settings.account.token;
    final client = ref.read(panelClientProvider);
    if (token.isEmpty || client == null) {
      if (ref.mounted) {
        state = state.copyWith(panelAvailable: false, panelReason: '');
      }
      return;
    }
    if (_inBackoff) {
      return;
    }
    try {
      final status = await client.meshStatus(token);
      if (!ref.mounted || ref.read(meowSettingsProvider).account.token != token) {
        return;
      }
      _apiOk();
      _applyPanelStatus(status);
      if (status.available) {
        await _fetchDevices(client, token);
      }
    } catch (error) {
      commonPrint.log('MeowNest status check failed: $error');
      if (!ref.mounted) {
        return;
      }
      await _handleApiError(error, client, token);
    }
  }

  void _applyPanelStatus(MeshPanelStatus status) {
    if (!status.available) {
      state = state.copyWith(
        panelAvailable: false,
        panelReason: status.reason,
        message: meshReasonText(status.reason, status.message),
        devices: const [],
        sharedDevices: const [],
        sites: const [],
        joinedAdmin: '',
        accessScope: '',
        clearDeviceLimit: true,
      );
      return;
    }
    state = state.copyWith(
      panelAvailable: true,
      panelReason: '',
      joinedAdmin: status.joinedAdmin,
      accessScope: status.accessScope,
      deviceLimit: status.deviceLimit,
      clearDeviceLimit: status.deviceLimit == null,
      clearMessage: state.status != MeowMeshPhase.error,
    );
  }

  Future<bool> setEnabled(bool enabled) async {
    if (state.busy) {
      return false;
    }
    final settings = ref.read(meowSettingsProvider);
    if (enabled == settings.meshEnabled) {
      return true;
    }
    state = state.copyWith(busy: true, clearMessage: true);
    try {
      if (!enabled) {
        _cancelTimers();
        _setAuthKey(null);
        await ref
            .read(meowSettingsProvider.notifier)
            .update((s) => s.copyWith(meshEnabled: false));
        if (ref.mounted) {
          state = state.copyWith(
            status: MeowMeshPhase.off,
            clearRuntime: true,
            clearMessage: true,
          );
        }
        await _reapplyProfile();
        return true;
      }

      final token = settings.account.token;
      final client = ref.read(panelClientProvider);
      if (token.isEmpty || client == null) {
        state = state.copyWith(
          status: MeowMeshPhase.error,
          message: '请先登录妙妙屋X 主控',
        );
        return false;
      }

      state = state.copyWith(status: MeowMeshPhase.enrolling);
      final panelStatus = await client.meshStatus(token);
      if (!ref.mounted) {
        return false;
      }
      _apiOk();
      _applyPanelStatus(panelStatus);
      if (!panelStatus.available) {
        state = state.copyWith(
          status: MeowMeshPhase.error,
          message: meshReasonText(panelStatus.reason, panelStatus.message),
        );
        return false;
      }

      await _refreshLocalIPv4s();
      final deviceList = await _fetchDevices(client, token);
      var stateNodeId = await _readStateNodeId();
      if (!ref.mounted) {
        return false;
      }
      final stale =
          stateNodeId != null &&
          deviceList != null &&
          deviceList.complete &&
          !deviceList.devices.any((d) => d.id == stateNodeId);
      final previousNodeId = stale ? stateNodeId : settings.meshNodeId;
      if (stale) {
        await _deleteStateDir();
        stateNodeId = null;
        if (ref.mounted) {
          state = state.copyWith(clearStateNodeId: true);
        }
      }

      final auto = await _resolveAutoHostname();
      final hostname = meshEffectiveHostname(
        custom: settings.meshCustomHostname,
        auto: auto,
      );

      var controlUrl = panelStatus.controlUrl;
      var magicDns = panelStatus.magicDns;
      var sites = [for (final s in state.sites) s.advertised];

      if (stateNodeId == null && _validAuthKey == null) {
        final enrollment = await client.meshEnroll(
          token,
          hostname: hostname,
          os: _osName(),
          version: meowxCompatVersion,
          previousNodeId: previousNodeId,
        );
        if (!ref.mounted) {
          return false;
        }
        _setAuthKey(enrollment.authKey);
        if (enrollment.controlUrl.isNotEmpty) {
          controlUrl = enrollment.controlUrl;
        }
        if (enrollment.magicDns.isNotEmpty) {
          magicDns = enrollment.magicDns;
        }
        if (enrollment.sites.isNotEmpty) {
          sites = [for (final s in enrollment.sites) s.advertised];
          state = state.copyWith(sites: enrollment.sites);
        }
      }

      if (controlUrl.isEmpty) {
        state = state.copyWith(
          status: MeowMeshPhase.error,
          message: '主控没有给出控制地址',
        );
        return false;
      }

      await ref
          .read(meowSettingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              meshEnabled: true,
              meshControlUrl: controlUrl,
              meshMagicDns: magicDns,
              meshSites: sites,
              meshAutoHostname: auto,
            ),
          );

      await _reapplyProfile();

      final running = ref.read(isStartProvider);
      if (ref.mounted) {
        state = state.copyWith(
          status: running ? MeowMeshPhase.connecting : MeowMeshPhase.idle,
          autoHostname: auto,
          clearMessage: true,
        );
      }
      if (running) {
        await _pollCore(timeoutMs: 10000);
        unawaited(_fetchDevices(client, token));
        _startPolling();
      }
      return true;
    } catch (error) {
      commonPrint.log('MeowNest enable failed: $error');
      if (ref.mounted) {
        final client = ref.read(panelClientProvider);
        final token = ref.read(meowSettingsProvider).account.token;
        final text = client != null && token.isNotEmpty
            ? await _handleApiError(error, client, token)
            : meshErrorText(error);
        if (ref.mounted) {
          state = state.copyWith(status: MeowMeshPhase.error, message: text);
        }
      }
      return false;
    } finally {
      if (ref.mounted) {
        state = state.copyWith(busy: false);
      }
    }
  }

  Future<void> refreshStatus() async {
    final auto = await _resolveAutoHostname();
    if (ref.mounted && auto != state.autoHostname) {
      state = state.copyWith(autoHostname: auto);
    }
    await _readStateNodeId();
    await _refreshLocalIPv4s();
    final settings = ref.read(meowSettingsProvider);
    final running = ref.read(isStartProvider);

    if (!settings.meshEnabled) {
      if (ref.mounted) {
        state = state.copyWith(status: MeowMeshPhase.off, clearRuntime: true);
      }
    } else if (!running) {
      if (ref.mounted) {
        state = state.copyWith(status: MeowMeshPhase.idle, clearRuntime: true);
      }
    } else {
      await _pollCore(timeoutMs: 5000);
    }

    final token = settings.account.token;
    final client = ref.read(panelClientProvider);
    if (token.isNotEmpty && client != null && !_inBackoff) {
      try {
        final panelStatus = await client.meshStatus(token);
        if (!ref.mounted) {
          return;
        }
        _apiOk();
        _applyPanelStatus(panelStatus);
        if (panelStatus.available) {
          await _fetchDevices(client, token);
        }
      } catch (error) {
        commonPrint.log('MeowNest refresh failed: $error');
        if (ref.mounted) {
          await _handleApiError(error, client, token);
        }
      }
    }
    _syncPhase();
  }

  Future<String?> updateCustomHostname(String raw) async {
    final parsed = parseMeshCustomHostname(raw);
    if (parsed.error != null) {
      return parsed.error;
    }
    final before = ref.read(meowSettingsProvider);
    if (parsed.name == before.meshCustomHostname) {
      return null;
    }
    await ref
        .read(meowSettingsProvider.notifier)
        .update((s) => s.copyWith(meshCustomHostname: parsed.name));
    if (before.meshEnabled) {
      await _reapplyProfile();
      if (ref.read(isStartProvider)) {
        _scheduleWake();
      }
    }
    return null;
  }

  Future<void> leaveMesh() async {
    if (state.busy) {
      return;
    }
    final settings = ref.read(meowSettingsProvider);
    final id =
        state.stateNodeId ??
        settings.meshNodeId ??
        state.selfDevice(settings.meshNodeId)?.id;
    final client = ref.read(panelClientProvider);
    final token = settings.account.token;
    if (id != null && client != null && token.isNotEmpty) {
      state = state.copyWith(busy: true, clearMessage: true);
      try {
        await client.meshDeleteDevice(token, id);
      } catch (error) {
        final gone =
            (error is MeshApiException && error.status == 404) ||
            error.toString().contains('不存在');
        if (!gone) {
          final text = await _handleApiError(error, client, token);
          if (ref.mounted) {
            state = state.copyWith(status: MeowMeshPhase.error, message: text);
          }
          return;
        }
      } finally {
        if (ref.mounted) {
          state = state.copyWith(busy: false);
        }
      }
    }
    await _deleteStateDir();
    await ref
        .read(meowSettingsProvider.notifier)
        .update((s) => s.copyWith(clearMeshNodeId: true));
    if (ref.mounted) {
      state = state.copyWith(clearStateNodeId: true);
    }
    await setEnabled(false);
    await refreshPanelStatus();
  }

  Future<void> onAccountLoggedOut() async {
    _cancelTimers();
    _setAuthKey(null);
    final wasEnabled = ref.read(meowSettingsProvider).meshEnabled;
    await ref
        .read(meowSettingsProvider.notifier)
        .update((s) => s.copyWith(meshEnabled: false));
    if (ref.mounted) {
      state = MeowMeshUiState(autoHostname: state.autoHostname);
    }
    if (wasEnabled) {
      await _reapplyProfile();
    }
  }

  Future<void> _reapplyProfile() async {
    try {
      await ref.read(setupActionProvider.notifier).applyProfile(force: true);
      if (system.isAndroid && ref.read(isStartProvider)) {
        await ref.read(setupActionProvider.notifier).restartVpn();
      }
    } catch (error) {
      commonPrint.log('MeowNest profile reapply failed: $error');
    }
  }

  void _scheduleWake() {
    _wakeTimer?.cancel();
    _wakeTimer = Timer(_wakeDelay, () {
      unawaited(_wakeAndPoll());
    });
  }

  Future<void> _wakeAndPoll() async {
    if (!ref.mounted ||
        !ref.read(meowSettingsProvider).meshEnabled ||
        !ref.read(isStartProvider)) {
      return;
    }
    await _pollCore(timeoutMs: 10000);
    _startPolling();
  }

  void _startPolling() {
    _pollUntil = DateTime.now().add(const Duration(seconds: 60));
    _pollTimer ??= Timer.periodic(const Duration(seconds: 3), (_) {
      final until = _pollUntil;
      if (!ref.mounted ||
          until == null ||
          DateTime.now().isAfter(until) ||
          !ref.read(meowSettingsProvider).meshEnabled ||
          !ref.read(isStartProvider)) {
        _pollTimer?.cancel();
        _pollTimer = null;
        return;
      }
      unawaited(_pollTick());
    });
  }

  Future<void> _pollTick() async {
    await _readStateNodeId();
    await _pollCore(timeoutMs: 5000);
    if (state.status == MeowMeshPhase.connected) {
      _pollTimer?.cancel();
      _pollTimer = null;
      final client = ref.read(panelClientProvider);
      final token = ref.read(meowSettingsProvider).account.token;
      if (client != null && token.isNotEmpty && !_inBackoff) {
        unawaited(_fetchDevices(client, token));
      }
    }
  }

  Future<void> _pollCore({required int timeoutMs}) async {
    if (!ref.read(meowSettingsProvider).meshEnabled ||
        !ref.read(isStartProvider)) {
      return;
    }
    try {
      final raw = await ref
          .read(coreHandlerProvider)
          .meowTailscaleStatus(meshOutboundName, timeout: timeoutMs);
      if (!ref.mounted) {
        return;
      }
      final parsed = TailscaleRuntimeStatus.parseEnvelope(raw);
      final runtime = parsed.status;
      if (runtime == null) {
        if (parsed.error != null) {
          commonPrint.log('MeowNest core status error: ${parsed.error}');
        }
        _syncPhase();
        return;
      }
      state = state.copyWith(
        runtime: runtime,
        clearMessage: runtime.running,
      );
      if (runtime.running) {
        _setAuthKey(null);
        final id = runtime.self?.id;
        if (id != null && id != ref.read(meowSettingsProvider).meshNodeId) {
          unawaited(
            ref
                .read(meowSettingsProvider.notifier)
                .update((s) => s.copyWith(meshNodeId: id)),
          );
        }
      }
      _syncPhase();
    } catch (error) {
      commonPrint.log('MeowNest core status call failed: $error');
    }
  }

  void _syncPhase() {
    if (!ref.mounted) {
      return;
    }
    final settings = ref.read(meowSettingsProvider);
    if (!settings.meshEnabled) {
      if (state.status != MeowMeshPhase.off) {
        state = state.copyWith(status: MeowMeshPhase.off);
      }
      return;
    }
    if (!ref.read(isStartProvider)) {
      if (state.status != MeowMeshPhase.idle) {
        state = state.copyWith(status: MeowMeshPhase.idle);
      }
      return;
    }
    final runtime = state.runtime;
    if (runtime != null) {
      final next = runtime.running
          ? MeowMeshPhase.connected
          : MeowMeshPhase.connecting;
      if (state.status != next) {
        state = state.copyWith(status: next);
      }
      return;
    }
    final self = state.selfDevice(settings.meshNodeId);
    final next = self != null && self.online
        ? MeowMeshPhase.connected
        : MeowMeshPhase.connecting;
    if (state.status != next) {
      state = state.copyWith(status: next);
    }
  }

  Future<MeshDeviceList?> _fetchDevices(
    PanelClient client,
    String token,
  ) async {
    try {
      final list = await client.meshDevices(token);
      if (!ref.mounted ||
          ref.read(meowSettingsProvider).account.token != token) {
        return null;
      }
      _apiOk();
      state = state.copyWith(
        devices: list.devices,
        sites: list.sites,
        sharedDevices: list.sharedDevices,
      );
      final settings = ref.read(meowSettingsProvider);
      if (settings.meshEnabled && list.complete) {
        final nextSites = [for (final s in list.sites) s.advertised];
        if (!listEquals(nextSites, settings.meshSites)) {
          await ref
              .read(meowSettingsProvider.notifier)
              .update((s) => s.copyWith(meshSites: nextSites));
          unawaited(_reapplyProfile());
        }
      }
      return list;
    } catch (error) {
      commonPrint.log('MeowNest devices fetch failed: $error');
      if (ref.mounted) {
        await _handleApiError(error, client, token);
      }
      return null;
    }
  }

  void _apiOk() {
    _backoffUntil = null;
    _backoffFailures = 0;
  }

  Future<String> _handleApiError(
    Object error,
    PanelClient client,
    String token,
  ) async {
    switch (meshErrorAction(error)) {
      case MeshErrorAction.relogin:
        if (ref.read(meowSettingsProvider).account.token == token) {
          await ref.read(meowAccountProvider.notifier).sessionExpired();
        }
      case MeshErrorAction.recheck || MeshErrorAction.conflict:
        try {
          final status = await client.meshStatus(token);
          if (ref.mounted) {
            _applyPanelStatus(status);
          }
        } catch (_) {}
      case MeshErrorAction.backoff:
        _backoffFailures++;
        _backoffUntil = DateTime.now().add(meshBackoff(_backoffFailures));
      case MeshErrorAction.unreachable || MeshErrorAction.other:
        break;
    }
    if (!ref.mounted) {
      return meshErrorText(error);
    }
    return meshErrorText(
      error,
      reason: state.panelReason,
      deviceLimit: state.deviceLimit,
    );
  }

  Future<int?> _readStateNodeId() async {
    int? id;
    try {
      final home = await appPath.homeDirPath;
      final file = File(p.join(home, meshStateDir, meshStateFile));
      if (await file.exists()) {
        id = meshNodeIdFromState(await file.readAsString());
      }
    } catch (_) {}
    if (ref.mounted && id != state.stateNodeId) {
      state = id == null
          ? state.copyWith(clearStateNodeId: true)
          : state.copyWith(stateNodeId: id);
    }
    if (id != null) {
      _setAuthKey(null);
    }
    return id;
  }

  Future<void> _deleteStateDir() async {
    try {
      final home = await appPath.homeDirPath;
      final dir = Directory(p.join(home, meshStateDir));
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (error) {
      commonPrint.log('MeowNest state dir cleanup failed: $error');
    }
  }

  static bool _isVirtualInterface(String name) {
    final lower = name.toLowerCase();
    return const [
      'tun',
      'vpn',
      'tap',
      'ppp',
      'meowx',
      'wintun',
      'tailscale',
      'utun',
      'wg',
    ].any(lower.contains);
  }

  Future<void> _refreshLocalIPv4s() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      final meshCidr = Ipv4Cidr.parse(meshDeviceCidr)!;
      final fakeCidr = Ipv4Cidr.parse('198.18.0.0/15')!;
      final ips = [
        for (final iface in interfaces)
          if (!_isVirtualInterface(iface.name))
            for (final addr in iface.addresses)
              if (parseIpv4(addr.address) case final ip?
                  when !meshCidr.contains(ip) && !fakeCidr.contains(ip))
                addr.address,
      ]..sort();
      _localIPv4s = ips;
    } catch (error) {
      commonPrint.log('MeowNest local IPv4 list failed: $error');
    }
  }

  Future<String> _resolveAutoHostname() async {
    final fallback = 'meowx-${_osName().toLowerCase()}';
    try {
      return meshHostname(Platform.localHostname, fallback: fallback);
    } catch (_) {
      return fallback;
    }
  }

  static String _osName() {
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
}

final meowMeshProvider = NotifierProvider<MeowMeshController, MeowMeshUiState>(
  MeowMeshController.new,
);
