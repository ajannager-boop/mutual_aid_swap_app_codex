import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/demo/demo_store.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/rate_limiter.dart';
import '../../l10n/app_localizations.dart';

final Set<String> _inFlight = {};

/// Shared "show interest" flow: optional intro dialog, apply (or
/// waitlist when full), owner notification on newly created interest.
/// Used by Home cards and the listing detail CTA so detail works from
/// every entry point (public profile, chat header, moderation, deep
/// link), not only when Home handles a pop result.
Future<void> showInterestFlow(
  BuildContext context,
  WidgetRef ref,
  RequestModel request, {
  required String uid,
  required String actorName,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  if (request.ownerId == uid) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.ownListingHint)));
    return;
  }
  if (!request.isOpen || request.isExpired) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.statusClosed)));
    return;
  }
  if (_inFlight.contains(request.id)) return;
  final waitlist = request.isFull;
  final introController = TextEditingController();
  final send = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.introTitle),
      content: TextField(
        controller: introController,
        maxLength: 280,
        maxLines: 3,
        decoration: InputDecoration(
          hintText: l10n.introHint,
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.commonCancel)),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.sendInterest)),
      ],
    ),
  );
  if (send != true || !context.mounted) return;
  if (!await RateLimiter.tryAcquire('applications', kApplicationLimit)) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.rateLimitReached)));
    return;
  }
  _inFlight.add(request.id);
  try {
    final created = await ref.read(applicationRepositoryProvider).apply(
          requestId: request.id,
          ownerId: request.ownerId,
          applicantId: uid,
          waitlist: waitlist,
          intro: introController.text,
        );
    if (created) {
      await ref.read(notificationRepositoryProvider).notify(
            recipientId: request.ownerId,
            type: NotificationType.applicationReceived,
            actorId: uid,
            actorName: actorName,
            listingId: request.id,
            listingTitle: request.title,
            applicationId: '${request.id}_$uid',
            dedupeKey: 'interest_${request.id}_$uid',
          );
    }
    messenger.showSnackBar(
      SnackBar(
          content: Text(!created
              ? l10n.alreadyInterestedSnack
              : waitlist
                  ? l10n.waitlistSnack
                  : DemoStore.instance.demoMode
                      ? l10n.demoOwnerReplied
                      : l10n.interestSavedSnack)),
    );
  } catch (_) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.interestFailedSnack)),
    );
  } finally {
    _inFlight.remove(request.id);
    introController.dispose();
  }
}
