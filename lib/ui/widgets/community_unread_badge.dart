import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/community_model.dart';
import '../../core/models/message_model.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';

/// Unread count for a community chat thread: messages from other
/// members newer than the user's readState marker. Renders
/// nothing when there is nothing unread (or the user is not a
/// member, in which case the thread is not readable anyway).
class CommunityUnreadBadge extends ConsumerWidget {
  final String communityId;
  final String uid;
  const CommunityUnreadBadge(
      {super.key, required this.communityId, required this.uid});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (uid.isEmpty) return const SizedBox.shrink();
    return StreamBuilder<Map<String, DateTime>>(
      stream: ref.watch(personalRepositoryProvider).watchReadState(uid),
      builder: (context, readSnap) {
        final marker = readSnap.data?[communityThreadKey(communityId)];
        return StreamBuilder<List<MessageModel>>(
          stream: ref
              .watch(messageRepositoryProvider)
              .watchCommunityMessages(communityId, limit: 100),
          builder: (context, snap) {
            final messages = snap.data ?? const <MessageModel>[];
            final unread = messages
                .where((m) =>
                    m.senderId != uid &&
                    (marker == null || m.createdAt.isAfter(marker)))
                .length;
            if (unread == 0) return const SizedBox.shrink();
            final l10n = AppLocalizations.of(context)!;
            return Semantics(
              label: l10n.unreadCount(unread),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.badgeRed,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  unread > 99 ? '99+' : '$unread',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
