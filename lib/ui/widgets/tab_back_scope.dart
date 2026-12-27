import 'package:flutter/material.dart';

/// Back behavior for the bottom-nav tab shell.
///
/// On a non-home tab, Android back returns to the Home tab instead
/// of leaving the app; on Home, back keeps its default meaning
/// (exit). Routes pushed above the shell (listing detail, chat,
/// settings pages...) pop normally first, because this scope
/// belongs to the shell route only.
class TabBackScope extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onSelectTab;
  final Widget child;

  const TabBackScope({
    super.key,
    required this.tab,
    required this.onSelectTab,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && tab != 0) onSelectTab(0);
      },
      child: child,
    );
  }
}
