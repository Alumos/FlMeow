import 'package:flutter/widgets.dart';

class MeowStrings {
  const MeowStrings._({required this.isZh});

  factory MeowStrings.of(BuildContext context) =>
      MeowStrings.fromLocale(Localizations.maybeLocaleOf(context));

  factory MeowStrings.fromLocale(Locale? locale) =>
      MeowStrings._(isZh: locale?.languageCode == 'zh');

  final bool isZh;

  String get sectionTitle => isZh ? '妙妙屋X' : 'MeowX';
  String get panelTitle => isZh ? '妙妙屋X 主控' : 'MeowX Panel';
  String get panelLogin => isZh ? '登录妙妙屋X 主控' : 'Sign In to MeowX Panel';
  String get meshTitle => isZh ? '喵窝组网' : 'MeowNest Mesh';
  String get meshShortTitle => isZh ? '喵窝' : 'MeowNest';

  String get notSignedIn => isZh ? '未登录' : 'Not signed in';
  String get signedIn => isZh ? '已登录' : 'Signed in';
  String get sessionExpired => isZh ? '登录已过期' : 'Session expired';
  String get sessionExpiredMessage => isZh
      ? '登录已过期，请重新登录。已导入的本地订阅不受影响。'
      : 'Session expired. Sign in again. Local profiles are kept.';

  String get panelHost => isZh ? '主控地址' : 'Panel URL';
  String get panelHostHint => 'https://panel.example.com';
  String get username => isZh ? '用户名' : 'Username';
  String get usernameHint => isZh ? '输入用户名' : 'Enter username';
  String get password => isZh ? '密码' : 'Password';
  String get passwordHint => isZh ? '输入密码' : 'Enter password';
  String get signIn => isZh ? '登录' : 'Sign in';
  String get scanQrSignIn => isZh ? '扫码登录' : 'Scan QR to sign in';
  String get loginLinkSignIn => isZh ? '使用登录链接' : 'Sign in with login link';
  String get loginLinkTitle => isZh ? '输入登录链接' : 'Enter login link';
  String get invalidLoginQr =>
      isZh ? '不是有效的妙妙屋X 登录二维码或链接' : 'Invalid MeowX login QR code or link';
  String get confirmQrLoginTitle => isZh ? '确认登录主控' : 'Confirm Panel Sign-In';
  String confirmQrLoginMessage(String host) => isZh
      ? '是否使用此一次性登录码登录主控「$host」？'
      : 'Sign in to panel "$host" with this code?';
  String get signOut => isZh ? '退出登录' : 'Sign out';
  String get signOutConfirm => isZh
      ? '退出登录将删除从本主控导入的本地订阅并关闭喵窝，确定继续吗？'
      : 'Signing out removes local profiles from this panel and turns off MeowNest. Continue?';
  String get signedInBanner => isZh ? '已登录主控' : 'Signed in to panel';
  String get signedOutBanner => isZh ? '已退出登录' : 'Signed out';

  String get twoFactorTitle => isZh ? '两步验证' : 'Two-Factor Verification';
  String get twoFactorCode => isZh ? '验证码' : '2FA Code';
  String get recoveryCode => isZh ? '恢复码' : 'Recovery Code';
  String get recoveryCodeHint => isZh ? '输入恢复码' : 'Enter recovery code';
  String get useRecoveryCode => isZh ? '使用恢复码' : 'Use recovery code';
  String get useAuthenticator => isZh ? '使用验证器验证码' : 'Use authenticator code';
  String get verify => isZh ? '验证' : 'Verify';
  String get backToLogin => isZh ? '返回重新输入账号' : 'Back to credentials';

  String get hostRequired => isZh ? '请输入主控地址' : 'Panel URL is required';
  String get credentialsRequired =>
      isZh ? '请输入用户名和密码' : 'Username and password are required';
  String get codeRequired => isZh ? '请输入验证码' : 'Verification code is required';

  String get accountSection => isZh ? '账户' : 'Account';
  String get mySubscriptions => isZh ? '我的订阅' : 'My Subscriptions';
  String get loadingSubscriptions =>
      isZh ? '正在获取订阅列表…' : 'Loading subscriptions…';
  String get loadFailed => isZh ? '加载失败' : 'Failed to load';
  String get noSubscriptions => isZh ? '当前账号下暂无订阅' : 'No subscriptions found';
  String get importSub => isZh ? '导入' : 'Import';
  String get updateSub => isZh ? '更新' : 'Update';
  String get importFromPanel => isZh ? '从妙妙屋X 主控导入' : 'Import from MeowX Panel';
  String importSuccess(String name) =>
      isZh ? '已导入并切换至「$name」' : 'Imported and selected "$name"';
  String get refresh => isZh ? '刷新' : 'Refresh';
  String get retry => isZh ? '重试' : 'Retry';
  String get cancel => isZh ? '取消' : 'Cancel';
  String get confirm => isZh ? '确定' : 'Confirm';

  String get options => isZh ? '选项' : 'Options';
  String get useMeowxUa =>
      isZh ? '使用 MeowX 订阅 UA' : 'Use MeowX Subscription UA';
  String get useMeowxUaDesc => isZh
      ? '拉取订阅时携带 MeowX 客户端标识，获取专属节点'
      : 'Send MeowX client UA when fetching subscriptions';
  String get stripTailscale =>
      isZh ? '停用订阅自带 Tailscale 节点' : 'Strip Subscription Tailscale Nodes';
  String get stripTailscaleDesc => isZh
      ? '避免与喵窝组网或其他组网节点冲突'
      : 'Prevent conflicts with MeowNest or other mesh nodes';

  String get enableMesh => isZh ? '启用喵窝' : 'Enable MeowNest';
  String get manageMesh => isZh ? '管理喵窝设备' : 'Manage MeowNest';
  String get meshStatus => isZh ? '状态' : 'Status';
  String get meshOff => isZh ? '已关闭' : 'Off';
  String get meshIdle => isZh ? '已打开 · 等待启动代理' : 'Enabled · Waiting for proxy';
  String get meshEnrolling => isZh ? '正在向主控申请入网…' : 'Enrolling device…';
  String get meshConnecting => isZh ? '连接中…' : 'Connecting…';
  String get meshConnected => isZh ? '已连接' : 'Connected';
  String meshConnectedCount(int n) =>
      n > 0 ? (isZh ? '已连接 · $n 台在线' : 'Connected · $n online') : meshConnected;
  String get meshError => isZh ? '连接异常' : 'Error';

  String get localIp => isZh ? '本机地址' : 'Local IP';
  String get magicDns => 'MagicDNS';
  String get engineState => isZh ? '内核状态' : 'Engine State';
  String get deviceName => isZh ? '设备名称' : 'Device Name';
  String get autoHostname => isZh ? '自动' : 'Auto';
  String get deviceNameUpdated => isZh ? '设备名称已更新' : 'Device name updated';
  String get accessScope => isZh ? '访问范围' : 'Access Scope';
  String get deviceLimit => isZh ? '设备上限' : 'Device Limit';
  String joinedAdminLabel(String admin) =>
      isZh ? '已加入 $admin 的喵窝' : 'Joined $admin\'s MeowNest';

  String get activeSites => isZh ? '已接入站点' : 'Active Sites';
  String get mappedSite => isZh ? '已映射网段' : 'Mapped CIDR';
  String get myDevices => isZh ? '我的设备' : 'My Devices';
  String get sharedDevices => isZh ? '共享设备' : 'Shared Devices';
  String get noDevices => isZh ? '暂无设备' : 'No devices';
  String get thisDevice => isZh ? '本机' : 'This device';
  String get online => isZh ? '在线' : 'Online';
  String get offline => isZh ? '离线' : 'Offline';
  String get siteRouter => isZh ? '站点路由器' : 'Site Router';
  String copiedText(String value) => isZh ? '已复制：$value' : 'Copied: $value';

  String get loginRequiredForMesh => isZh
      ? '请先登录妙妙屋X 主控以使用喵窝组网。'
      : 'Sign in to MeowX Panel first to use MeowNest.';
  String get signInNow => isZh ? '前往登录' : 'Sign in';
  String get tunTip => isZh
      ? '建议开启 TUN 模式以完整访问喵窝内的局域网设备、SSH 与 ICMP 服务。'
      : 'TUN mode is recommended for full LAN, SSH, and ICMP access inside MeowNest.';
  String get leaveMesh => isZh ? '退出喵窝并移除本机' : 'Leave MeowNest';
  String get leaveMeshConfirm => isZh
      ? '将从主控删除本机设备记录并关闭喵窝，下次开启需重新入网。确定继续吗？'
      : 'Remove this device from the panel and disable MeowNest?';
  String get leftMeshBanner => isZh ? '已退出喵窝' : 'Left MeowNest';

  String get delayTestMode => isZh ? '测速方式' : 'Delay test mode';
  String get delayTestModeHttp => 'HTTP';
  String get delayTestModeTcp => 'TCP';

  String trafficSummary(String used, String total) => '$used / $total';
  String expiresOn(String date) => isZh ? '到期：$date' : 'Expires: $date';
}
