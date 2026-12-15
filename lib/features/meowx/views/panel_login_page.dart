import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account/account_actions.dart';
import '../account/account_store.dart';
import '../panel/models.dart';
import '../strings.dart';

class MeowPanelLoginForm extends ConsumerStatefulWidget {
  const MeowPanelLoginForm({super.key, this.onSignedIn});

  final VoidCallback? onSignedIn;

  @override
  ConsumerState<MeowPanelLoginForm> createState() => _MeowPanelLoginFormState();
}

class _MeowPanelLoginFormState extends ConsumerState<MeowPanelLoginForm> {
  late final TextEditingController _hostController;
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();

  String? _twoFactorToken;
  bool _useRecovery = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final savedHost = ref.read(meowSettingsProvider).account.host;
    _hostController = TextEditingController(text: savedHost);
  }

  @override
  void dispose() {
    _hostController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submitCredentials() async {
    final s = MeowStrings.of(context);
    final host = _hostController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    if (host.isEmpty) {
      setState(() => _error = s.hostRequired);
      return;
    }
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = s.credentialsRequired);
      return;
    }
    setState(() => _error = null);
    try {
      final result = await ref
          .read(meowAccountProvider.notifier)
          .login(host: host, username: username, password: password);
      if (!mounted) {
        return;
      }
      switch (result) {
        case LoginSuccess():
          _passwordController.clear();
          dialogs.showBanner(s.signedInBanner, level: BannerLevel.success);
          widget.onSignedIn?.call();
        case LoginNeeds2FA(:final twoFactorToken):
          setState(() {
            _twoFactorToken = twoFactorToken;
            _useRecovery = false;
            _codeController.clear();
          });
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _submit2fa() async {
    final s = MeowStrings.of(context);
    final token = _twoFactorToken;
    final code = _codeController.text.trim();
    if (token == null || token.isEmpty) {
      return;
    }
    if (code.isEmpty) {
      setState(() => _error = s.codeRequired);
      return;
    }
    setState(() => _error = null);
    try {
      final result = await ref
          .read(meowAccountProvider.notifier)
          .complete2fa(
            twoFactorToken: token,
            code: code,
            recovery: _useRecovery,
          );
      if (!mounted) {
        return;
      }
      if (result is LoginSuccess) {
        _passwordController.clear();
        _codeController.clear();
        dialogs.showBanner(s.signedInBanner, level: BannerLevel.success);
        widget.onSignedIn?.call();
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = _errorMessage(error));
    }
  }

  String _errorMessage(Object error) {
    if (error is PanelException) {
      return error.message;
    }
    return error.toString();
  }

  @override
  Widget build(BuildContext context) {
    final s = MeowStrings.of(context);
    final busy = ref.watch(meowAccountProvider.select((state) => state.busy));
    final colorScheme = context.colorScheme;
    final needs2fa = _twoFactorToken != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ErrorBanner(message: _error),
        if (!needs2fa)
          generateSection(
            title: s.panelLogin,
            items: [
              FormRow(
                title: s.panelHost,
                trailing: FormRowTextField(
                  controller: _hostController,
                  hintText: s.panelHostHint,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.singleLineFormatter,
                  ],
                ),
              ),
              FormRow(
                title: s.username,
                trailing: FormRowTextField(
                  controller: _usernameController,
                  hintText: s.usernameHint,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.singleLineFormatter,
                  ],
                ),
              ),
              FormRow(
                title: s.password,
                trailing: FormRowSecretTextField(
                  controller: _passwordController,
                  hintText: s.passwordHint,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) {
                    if (!busy) {
                      unawaited(_submitCredentials());
                    }
                  },
                ),
              ),
            ],
          )
        else
          generateSection(
            title: s.twoFactorTitle,
            items: [
              FormRow(
                title: _useRecovery ? s.recoveryCode : s.twoFactorCode,
                trailing: FormRowTextField(
                  controller: _codeController,
                  hintText: _useRecovery ? s.recoveryCodeHint : '000000',
                  autocorrect: false,
                  keyboardType: _useRecovery
                      ? TextInputType.text
                      : TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.singleLineFormatter,
                  ],
                  onFieldSubmitted: (_) {
                    if (!busy) {
                      unawaited(_submit2fa());
                    }
                  },
                ),
              ),
              ListItem(
                title: Text(
                  _useRecovery ? s.useAuthenticator : s.useRecoveryCode,
                ),
                onTap: busy
                    ? null
                    : () {
                        setState(() {
                          _useRecovery = !_useRecovery;
                          _error = null;
                          _codeController.clear();
                        });
                      },
              ),
              ListItem(
                title: Text(s.backToLogin),
                onTap: busy
                    ? null
                    : () {
                        setState(() {
                          _twoFactorToken = null;
                          _error = null;
                          _codeController.clear();
                        });
                      },
              ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: FilledButton(
            onPressed: busy
                ? null
                : () {
                    unawaited(needs2fa ? _submit2fa() : _submitCredentials());
                  },
            child: busy
                ? ActivityIndicator(size: 18, color: colorScheme.onPrimary)
                : Text(needs2fa ? s.verify : s.signIn),
          ),
        ),
      ],
    );
  }
}

class MeowPanelLoginPage extends ConsumerWidget {
  const MeowPanelLoginPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MeowStrings.of(context);
    final busy = ref.watch(meowAccountProvider.select((state) => state.busy));
    return Scaffold(
      title: s.panelLogin,
      isLoading: busy,
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
          top: context.sectionsTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        children: [
          MeowPanelLoginForm(
            onSignedIn: () {
              if (context.mounted && Navigator.of(context).canPop()) {
                Navigator.of(context).pop(true);
              }
            },
          ),
        ],
      ),
    );
  }
}
