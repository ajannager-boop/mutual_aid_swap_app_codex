import 'package:flutter/material.dart';
import '../../core/application_flow.dart';
import '../../core/models/request_model.dart';
import '../../core/owner_actions.dart';
import '../../l10n/app_localizations.dart';

/// Retry only outstanding status changes, even after the closed card moves tabs.
void showOwnerResult(
    BuildContext context,
    OwnerActions actions,
    RequestModel listing,
    InterestUpdate update,
    InterestResult result,
    String success) {
  final t = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  void report(InterestResult latest, int total) {
    if (!messenger.mounted) return;
    final count = total + latest.changed;
    final summary = update == InterestUpdate.waitlist
        ? t.ownerWaitlisted(count)
        : t.ownerEnded(count);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
        duration: Duration(seconds: latest.needsRetry ? 12 : 5),
        content: Text([
          success,
          if (count > 0) summary,
          if (latest.incomplete) t.ownerIncomplete,
          if (latest.missedParticipants.isNotEmpty) t.cancelNoticeIncomplete
        ].join(' ')),
        action: latest.needsRetry
            ? SnackBarAction(
                label: t.commonRetry,
                onPressed: () async {
                  final next = await actions.retry(listing, update, latest);
                  report(next, count);
                })
            : null));
  }

  report(result, 0);
}
