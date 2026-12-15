import 'dart:async';

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account/account_store.dart';
import '../strings.dart';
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

PopupMenuItem buildMeowPanelProfileMenuItem(BuildContext context) {
  final s = MeowStrings.of(context);
  return PopupMenuItem(
    glyph: AppGlyphs.account,
    label: s.importFromPanel,
    onPressed: () {
      unawaited(BaseNavigator.push(context, const MeowPanelAccountPage()));
    },
  );
}
