import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';

enum LinkAction { retry, connections }

Future<LinkAction?> showLinkFailure(BuildContext context, String reason,
    {bool connections = false}) {
  final t = AppLocalizations.of(context)!;
  return showDialog<LinkAction>(
      context: context,
      builder: (ctx) => AlertDialog(
              scrollable: true,
              icon: const Icon(Icons.link_off_rounded),
              title: Text(t.linkOpenFailed),
              content: Text(reason),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(t.commonClose)),
                if (connections)
                  TextButton(
                      onPressed: () =>
                          Navigator.pop(ctx, LinkAction.connections),
                      child: Text(t.navConnections)),
                FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, LinkAction.retry),
                    icon: const Icon(Icons.refresh),
                    label: Text(t.commonRetry))
              ]));
}
