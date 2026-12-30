import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../core/demo_listing_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/demo/demo_store.dart';
import '../../core/status.dart';
import '../../core/models/application_model.dart';
import '../../core/models/request_model.dart';
import '../../core/application_flow.dart';
import '../../core/constants.dart';
import '../../core/deleted_listings.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_style.dart';
import '../widgets/empty_state.dart';
import '../widgets/translatable_text.dart';
import 'public_profile_screen.dart';
import 'chat_screen.dart';
import 'group_chat_screen.dart';
import 'request_form.dart';

class MyRequestsScreen extends ConsumerStatefulWidget {
  /// Listing to surface first + highlight (notification deep link
  /// to the incoming-interest action surface).
  final String? focusListingId;
  const MyRequestsScreen({super.key, this.focusListingId});
  @override
  ConsumerState<MyRequestsScreen> createState() => _MyRequestsScreenState();
}

class _MyRequestsScreenState extends ConsumerState<MyRequestsScreen> {
  final List<RequestModel> _all = [];
  final List<ApplicationModel> _apps = [];
  String _kind = 'all'; // all | request | offer
  final Map<String, String> _names = {};
  final Map<String, Future<String>> _nameFutures = {};
  Future<String> _nameFutureOf(String uid) =>
      _nameFutures.putIfAbsent(uid, () => _nameOf(uid));
  String _bucket = ApplicationStatus.active; // active | expired | all
  late final StreamSubscription<List<RequestModel>> _reqSub;
  late final StreamSubscription<List<ApplicationModel>> _appSub;
  bool _loadError = false;

  String get _uid {
    if (DemoStore.instance.demoMode) return DemoStore.demoUid;
    try {
      return FirebaseAuth.instance.currentUser?.uid ?? '';
    } catch (_) {
      return '';
    }
  }

  @override
  void initState() {
    super.initState();
    _reqSub =
        ref.read(requestRepositoryProvider).watchRequests().listen((list) {
      if (mounted) {
        setState(() {
          _all
            ..clear()
            ..addAll(list.where((r) => !DeletedListings.contains(r.id)));
        });
      }
    }, onError: (_) {
      if (mounted) setState(() => _loadError = true);
    });
    _appSub = ref
        .read(applicationRepositoryProvider)
        .watchApplications(_uid)
        .listen((list) {
      if (mounted) {
        setState(() {
          _apps
            ..clear()
            ..addAll(list);
        });
      }
    }, onError: (_) {
      if (mounted) setState(() => _loadError = true);
    });
  }

  @override
  void dispose() {
    _reqSub.cancel();
    _appSub.cancel();
    super.dispose();
  }

  Future<void> _delete(RequestModel r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(AppLocalizations.of(ctx)!.deleteRequestTitle),
        content: Text(AppLocalizations.of(ctx)!
            .deleteRequestBody(r.displayTitle(context))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(AppLocalizations.of(ctx)!.commonGiveUp)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(AppLocalizations.of(ctx)!.commonDelete)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // Optimistic removal: the card disappears on confirm, not
    // whenever the feed stream next emits (a full live page can
    // retain the deleted doc and resurrect it until refresh).
    // Restored if the delete actually fails.
    DeletedListings.mark(r.id);
    setState(() => _all.removeWhere((x) => x.id == r.id));
    final done = await _guard(
      () => ref.read(requestRepositoryProvider).deleteRequest(r.id),
      success: AppLocalizations.of(context)!.listingDeletedSnack,
    );
    if (!done && mounted) {
      DeletedListings.unmark(r.id);
      setState(() {
        if (!_all.any((x) => x.id == r.id)) _all.add(r);
      });
    }
  }

  Future<void> _close(RequestModel r) async {
    final done = await _guard(() async {
      await ref.read(requestRepositoryProvider).setStatus(r.id, 'closed');
      // Pending/chatting/waitlisted people get a closing note and
      // their interest ends; selected (active) connections continue.
      for (final app in _apps.where((a) =>
          a.requestId == r.id &&
          (a.status == ApplicationStatus.pending ||
              a.status == ApplicationStatus.chatting ||
              a.status == ApplicationStatus.waitlisted))) {
        await ref
            .read(applicationRepositoryProvider)
            .setStatus(app.id, ApplicationStatus.notSelected);
        await ref.read(notificationRepositoryProvider).notify(
              recipientId: app.applicantId,
              type: NotificationType.listingClosed,
              actorId: _uid,
              actorName: r.ownerName,
              listingId: r.id,
              listingTitle: r.title,
              applicationId: app.id,
            );
      }
    }, success: AppLocalizations.of(context)!.listingClosedSnack);
    if (!done) return;
  }

  Future<String> _nameOf(String uid) async {
    final cached = _names[uid];
    if (cached != null) return cached;
    var name = '';
    if (!DemoStore.instance.demoMode) {
      try {
        name =
            (await ref.read(userRepositoryProvider).getUser(uid))?.name ?? '';
      } catch (_) {}
    }
    if (name.isEmpty) {
      name = switch (uid) {
        'seed-demo-7' => 'Ayşe K.',
        'seed-demo-5' => 'Jonas B.',
        _ => uid.length > 8 ? uid.substring(0, 8) : uid,
      };
    }
    _names[uid] = name;
    return name;
  }

  /// Cancelling a group event closes the listing and notifies every
  /// accepted participant (in-app; no push backend).
  Future<void> _cancelEvent(RequestModel r) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.cancelEvent),
        content: Text(l10n.cancelEventBody),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.cancelEvent)),
        ],
      ),
    );
    if (ok != true) return;
    await _guard(() async {
      await ref.read(requestRepositoryProvider).setStatus(r.id, 'closed');
      final recipients = <String>{
        ...r.participants,
        ..._apps
            .where((a) =>
                a.requestId == r.id && a.status == ApplicationStatus.active)
            .map((a) => a.applicantId),
      }..remove(_uid);
      for (final uid in recipients) {
        await ref.read(notificationRepositoryProvider).notify(
              recipientId: uid,
              type: NotificationType.eventCancelled,
              actorId: _uid,
              actorName: r.ownerName,
              listingId: r.id,
              listingTitle: r.title,
            );
      }
    }, success: l10n.eventCancelledSnack);
  }

  bool _isExpiredListing(RequestModel r) =>
      r.status == 'expired' || (r.isOpen && r.isExpired);

  /// Expired/closed listings are never deleted automatically; one tap
  /// republishes with a fresh lifetime for its kind.
  Future<void> _republish(RequestModel r) async {
    final now = DateTime.now();
    final done = await _guard(
      () async {
        // A fresh cycle starts with free spots: stale participants
        // from the previous run would keep the listing "full" and
        // retain group-chat access. Their active connections end
        // as completed first (completing a 1:1 also closes the
        // listing, so this must precede reopening it).
        for (final app in _apps.where((a) =>
            a.requestId == r.id && a.status == ApplicationStatus.active)) {
          await ref
              .read(applicationRepositoryProvider)
              .setStatus(app.id, 'completed');
        }
        await ref.read(requestRepositoryProvider).updateRequest(r.copyWith(
              status: 'open',
              createdAt: now,
              expiresAt: now.add(Duration(days: defaultValidDaysFor(r.kind))),
            ));
        // updateRequest deliberately strips participants, so
        // reset the spot list explicitly.
        if (r.participants.length > 1 ||
            (r.participants.isNotEmpty && r.participants.first != _uid)) {
          await ref
              .read(requestRepositoryProvider)
              .setParticipants(r.id, [_uid]);
        }
      },
      success: AppLocalizations.of(context)!.listingRepublishedSnack,
    );
    if (!done || !mounted) return;
    setState(() => _bucket = ApplicationStatus.active);
  }

  RequestModel? _listingOf(ApplicationModel a) =>
      _all.where((r) => r.id == a.requestId).firstOrNull;

  Future<void> _notifyApp(ApplicationModel a, String type) async {
    final listing = _listingOf(a);
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: a.applicantId,
          type: type,
          actorId: a.ownerId,
          actorName: listing?.ownerName ?? '',
          listingId: a.requestId,
          listingTitle: listing?.title ?? '',
          applicationId: a.id,
        );
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Every owner action reports success or failure; previously
  /// several threw silently (unhandled) or gave no feedback.
  Future<bool> _guard(Future<void> Function() action, {String? success}) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await action();
      if (success != null) _snack(success);
      return true;
    } on CapacityFullException {
      _snack(l10n.groupFull);
      return false;
    } catch (_) {
      _snack(l10n.actionFailedRetry);
      return false;
    }
  }

  /// Owner starts a 1:1 chat with an interested person before
  /// selecting. Capped at 5 open chats per listing — except
  /// unlimited offers, where everyone may be chatted with and
  /// selected (that is the point of lending to many neighbours).
  Future<void> _startChat(ApplicationModel a) async {
    final l10n = AppLocalizations.of(context)!;
    final chatting = _apps
        .where((x) =>
            x.requestId == a.requestId &&
            x.status == ApplicationStatus.chatting)
        .length;
    final listing0 = _listingOf(a);
    if (chatting >= 5 && !(listing0?.isUnlimited ?? false)) {
      _snack(l10n.chatLimitReached);
      return;
    }
    final done = await _guard(() async {
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(a.id, ApplicationStatus.chatting);
      await _notifyApp(a, NotificationType.chatStarted);
    });
    if (!done) return;
    final listing = _listingOf(a);
    if (!mounted || listing == null) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(
          request: listing,
          application: a.copyWith(status: ApplicationStatus.chatting)),
    ));
  }

  void _openAppChat(ApplicationModel a) {
    final listing = _listingOf(a);
    if (listing == null) return;
    if (listing.isGroup && a.status != ApplicationStatus.chatting) {
      Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => GroupChatScreen(request: listing)));
    } else {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ChatScreen(request: listing, application: a)));
    }
  }

  /// Selects an applicant into a spot. When the last spot fills,
  /// everyone still pending/chatting moves to the waitlist with a
  /// kind notification instead of silent ghosting.
  Future<void> _select(ApplicationModel a) async {
    final l10n = AppLocalizations.of(context)!;
    final listing = _listingOf(a);
    if (listing == null) return;
    final active = _apps
        .where((x) =>
            x.requestId == listing.id && x.status == ApplicationStatus.active)
        .length;
    if (listing.capacity > 0 && active >= listing.capacity) {
      _snack(l10n.groupFull);
      return;
    }
    final selected = await _guard(() async {
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(a.id, ApplicationStatus.active);
      await _notifyApp(a, NotificationType.applicationAccepted);
    });
    if (!selected) return;
    if (listing.capacity > 0 && active + 1 >= listing.capacity) {
      final others = _apps.where((x) =>
          x.requestId == listing.id &&
          x.id != a.id &&
          (x.status == ApplicationStatus.pending ||
              x.status == ApplicationStatus.chatting));
      for (final other in others) {
        await _guard(() async {
          await ref
              .read(applicationRepositoryProvider)
              .setStatus(other.id, ApplicationStatus.waitlisted);
          await _notifyApp(other, NotificationType.notSelected);
        });
      }
      _snack(
          others.isEmpty ? l10n.connectionAcceptedTitle : l10n.selectedSnack);
    } else {
      _snack(l10n.connectionAcceptedTitle);
    }
  }

  Future<void> _reject(ApplicationModel a) async {
    final l10n = AppLocalizations.of(context)!;
    await _guard(() async {
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(a.id, ApplicationStatus.rejected);
      await _notifyApp(a, NotificationType.applicationRejected);
    }, success: l10n.connectionRejectedTitle);
  }

  /// Removing a selected person frees a spot: waitlisted people
  /// get a heads-up so the owner can pick from them.
  Future<void> _removeSelected(ApplicationModel a) async {
    await _guard(() async {
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(a.id, ApplicationStatus.removed);
      await _notifyApp(a, NotificationType.participantRemoved);
      final waitlisted = _apps.where((x) =>
          x.requestId == a.requestId &&
          x.status == ApplicationStatus.waitlisted);
      for (final w in waitlisted) {
        await _notifyApp(w, NotificationType.spotOpened);
      }
    }, success: AppLocalizations.of(context)!.participantRemovedSnack);
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'open':
        return AppLocalizations.of(context)!.statusOpen;
      case 'completed':
        return AppLocalizations.of(context)!.completed;
      case 'closed':
        return AppLocalizations.of(context)!.statusClosed;
      case 'expired':
        return AppLocalizations.of(context)!.expired;
      default:
        return s;
    }
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'open':
        return AppColors.primaryOf(context);
      case 'completed':
        return AppColors.adaptive(
            context, const Color(0xFF2E7D32), const Color(0xFFA5D6A7));
      case 'closed':
        return AppColors.mutedOf(context);
      case 'expired':
        return AppColors.adaptive(
            context, const Color(0xFFC62828), const Color(0xFFEF9A9A));
      default:
        return AppColors.amberOf(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mineAll = _all.where((r) => r.ownerId == _uid).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final mine = mineAll.where((r) {
      final kindOk = _kind == 'all' || r.kind == _kind;
      final bucketOk = switch (_bucket) {
        ApplicationStatus.active => r.isOpen && !r.isExpired,
        'expired' => _isExpiredListing(r) ||
            r.status == 'closed' ||
            r.status == 'completed',
        _ => true,
      };
      // A focused listing (from a notification) is always visible
      // even if the current bucket/kind filter would hide it.
      if (r.id == widget.focusListingId) return true;
      return kindOk && bucketOk;
    }).toList()
      ..sort((a, b) => (b.id == widget.focusListingId ? 1 : 0)
          .compareTo(a.id == widget.focusListingId ? 1 : 0));
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)!.myRequests)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in [
                  (
                    ApplicationStatus.active,
                    AppLocalizations.of(context)!.activeTab
                  ),
                  ('expired', AppLocalizations.of(context)!.expired),
                  ('all', AppLocalizations.of(context)!.categoryAll),
                ])
                  ChoiceChip(
                    label: Text(o.$2),
                    selected: _bucket == o.$1,
                    onSelected: (_) => setState(() => _bucket = o.$1),
                  ),
                const SizedBox(width: 8),
                for (final o in [
                  ('all', AppLocalizations.of(context)!.categoryAll),
                  ('request', AppLocalizations.of(context)!.myRequestsTab),
                  ('offer', AppLocalizations.of(context)!.myOffersTab),
                ])
                  ChoiceChip(
                    label: Text(o.$2),
                    selected: _kind == o.$1,
                    onSelected: (_) => setState(() => _kind = o.$1),
                  ),
              ],
            ),
          ),
          Expanded(
            child: mine.isEmpty
                ? Center(
                    child: EmptyState(
                      icon: _loadError
                          ? Icons.cloud_off_outlined
                          : Icons.inbox_outlined,
                      title: _loadError
                          ? AppLocalizations.of(context)!.errorStateTitle
                          : AppLocalizations.of(context)!.noRequestsYet,
                      hint: _loadError
                          ? AppLocalizations.of(context)!.errorStateHint
                          : AppLocalizations.of(context)!.noRequestsYetHint,
                      actionLabel: _loadError
                          ? AppLocalizations.of(context)!.commonRetry
                          : AppLocalizations.of(context)!.addRequest,
                      actionIcon: _loadError
                          ? Icons.refresh_rounded
                          : Icons.add_rounded,
                      onAction: _loadError
                          ? () => setState(() => _loadError = false)
                          : () => showDialog<bool>(
                                context: context,
                                builder: (_) => const RequestFormDialog(),
                              ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: mine.length,
                    itemBuilder: (ctx, i) {
                      final r = mine[i];
                      final style = categoryStyle(r.offerCategory);
                      final incoming = _apps
                          .where(
                              (a) => a.requestId == r.id && a.ownerId == _uid)
                          .toList()
                        ..sort((a, b) {
                          int rank(String s) => switch (s) {
                                ApplicationStatus.pending => 0,
                                ApplicationStatus.chatting => 1,
                                ApplicationStatus.waitlisted => 2,
                                ApplicationStatus.active => 3,
                                'completed' => 4,
                                _ => 5,
                              };
                          final byRank =
                              rank(a.status).compareTo(rank(b.status));
                          return byRank != 0
                              ? byRank
                              : b.createdAt.compareTo(a.createdAt);
                        });
                      final listingFull = r.capacity > 0 &&
                          incoming
                                  .where((a) =>
                                      a.status == ApplicationStatus.active)
                                  .length >=
                              r.capacity;
                      final effectiveStatus =
                          _isExpiredListing(r) ? 'expired' : r.status;
                      final color = _statusColor(effectiveStatus);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(18),
                          border: r.id == widget.focusListingId
                              ? Border.all(color: AppColors.primary, width: 2)
                              : null,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    gradient:
                                        LinearGradient(colors: style.gradient),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(style.icon,
                                      color: Colors.white, size: 20),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    r.displayTitle(context),
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: text),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    _statusLabel(effectiveStatus),
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: color),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              r.sampleCopy(context)?.body ?? r.description,
                              style: TextStyle(fontSize: 13, color: muted),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (r.isGroup) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(Icons.groups_rounded,
                                      size: 16, color: muted),
                                  const SizedBox(width: 6),
                                  Text(
                                    r.isUnlimited
                                        ? '${incoming.where((a) => a.status == ApplicationStatus.active).length}/∞ · ${AppLocalizations.of(context)!.capacityUnlimited}'
                                        : AppLocalizations.of(context)!
                                            .participantsOf(
                                            incoming
                                                .where((a) =>
                                                    a.status ==
                                                    ApplicationStatus.active)
                                                .length,
                                            r.capacity,
                                          ),
                                    style:
                                        TextStyle(fontSize: 12, color: muted),
                                  ),
                                  const Spacer(),
                                  TextButton.icon(
                                    onPressed: () => Navigator.of(context)
                                        .push(MaterialPageRoute(
                                      builder: (_) =>
                                          GroupChatScreen(request: r),
                                    )),
                                    icon: const Icon(Icons.forum_rounded,
                                        size: 16),
                                    label: Text(AppLocalizations.of(context)!
                                        .groupChat),
                                  ),
                                ],
                              ),
                            ],
                            if (incoming.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                AppLocalizations.of(context)!
                                    .incomingInterests(incoming.length),
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: text),
                              ),
                              ...incoming.map((a) {
                                final l10n = AppLocalizations.of(context)!;
                                final statusText = switch (a.status) {
                                  ApplicationStatus.pending =>
                                    l10n.statusPending,
                                  ApplicationStatus.chatting =>
                                    l10n.statusChatting,
                                  ApplicationStatus.waitlisted =>
                                    l10n.waitlisted,
                                  ApplicationStatus.active => l10n.statusActive,
                                  'completed' => l10n.completed,
                                  ApplicationStatus.notSelected =>
                                    l10n.statusNotSelected,
                                  ApplicationStatus.rejected =>
                                    l10n.statusRejected,
                                  ApplicationStatus.withdrawn =>
                                    l10n.statusWithdrawn,
                                  ApplicationStatus.removed =>
                                    l10n.notifParticipantRemovedTitle,
                                  _ => a.status,
                                };
                                return Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.person_rounded,
                                              size: 16, color: muted),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: InkWell(
                                              onTap: () =>
                                                  Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      PublicProfileScreen(
                                                    uid: a.applicantId,
                                                    fallbackName:
                                                        _names[a.applicantId] ??
                                                            '',
                                                  ),
                                                ),
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 4),
                                                child: FutureBuilder<String>(
                                                  future: _nameFutureOf(
                                                      a.applicantId),
                                                  builder: (ctx, snap) => Text(
                                                    snap.data ?? '…',
                                                    style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: text,
                                                        decoration:
                                                            TextDecoration
                                                                .underline,
                                                        decorationColor:
                                                            AppColors.borderOf(
                                                                context)),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: AppColors.softOf(context),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(statusText,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color: muted)),
                                          ),
                                        ],
                                      ),
                                      if (a.intro.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                              top: 3, left: 22),
                                          child: DemoStore
                                                  .instance.translateMessages
                                              ? TranslatableText(
                                                  original: a.intro,
                                                  style: TextStyle(
                                                      fontSize: 12.5,
                                                      color: muted,
                                                      height: 1.35),
                                                  mutedColor: muted,
                                                )
                                              : Text(a.intro,
                                                  style: TextStyle(
                                                      fontSize: 12.5,
                                                      color: muted,
                                                      height: 1.35)),
                                        ),
                                      Wrap(
                                        spacing: 4,
                                        children: [
                                          if (a.status ==
                                                  ApplicationStatus.pending ||
                                              a.status ==
                                                  ApplicationStatus.waitlisted)
                                            TextButton.icon(
                                              onPressed: () => _startChat(a),
                                              icon: const Icon(
                                                  Icons
                                                      .chat_bubble_outline_rounded,
                                                  size: 16),
                                              label: Text(l10n.startChat),
                                            ),
                                          if (a.status ==
                                                  ApplicationStatus.chatting ||
                                              a.status ==
                                                  ApplicationStatus.active ||
                                              a.status == 'completed')
                                            TextButton.icon(
                                              onPressed: () => _openAppChat(a),
                                              icon: Icon(
                                                  a.status == 'completed' &&
                                                          a.chatReopenState !=
                                                              ChatReopenState
                                                                  .open
                                                      ? Icons
                                                          .inventory_2_outlined
                                                      : Icons
                                                          .chat_bubble_rounded,
                                                  size: 16),
                                              label: Text(a.status ==
                                                          'completed' &&
                                                      a.chatReopenState !=
                                                          ChatReopenState.open
                                                  ? l10n.chatArchiveOpen
                                                  : l10n.chat),
                                            ),
                                          if (a.status ==
                                                  ApplicationStatus.pending ||
                                              a.status ==
                                                  ApplicationStatus.chatting ||
                                              a.status ==
                                                  ApplicationStatus.waitlisted)
                                            FilledButton(
                                              style: FilledButton.styleFrom(
                                                minimumSize: const Size(0, 44),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 18),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            AppRadius.pill)),
                                              ),
                                              onPressed: listingFull
                                                  ? null
                                                  : () => _select(a),
                                              child: Text(listingFull
                                                  ? l10n.groupFull
                                                  : l10n.selectPerson),
                                            ),
                                          if (a.status ==
                                                  ApplicationStatus.pending ||
                                              a.status ==
                                                  ApplicationStatus.chatting ||
                                              a.status ==
                                                  ApplicationStatus.waitlisted)
                                            TextButton(
                                              onPressed: () => _reject(a),
                                              child: Text(l10n.commonReject),
                                            ),
                                          if (a.status ==
                                              ApplicationStatus.active)
                                            TextButton(
                                              onPressed: () =>
                                                  _removeSelected(a),
                                              child: Text(l10n.removeSelected),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              alignment: WrapAlignment.end,
                              children: [
                                if (_isExpiredListing(r) ||
                                    r.status == 'closed')
                                  FilledButton.icon(
                                    onPressed: () => _republish(r),
                                    icon: const Icon(Icons.refresh_rounded,
                                        size: 16),
                                    label: Text(AppLocalizations.of(context)!
                                        .republish),
                                  ),
                                if (r.status == 'open' && !r.isExpired) ...[
                                  if (r.isGroup)
                                    TextButton.icon(
                                      onPressed: () => _cancelEvent(r),
                                      icon: const Icon(Icons.event_busy_rounded,
                                          size: 16),
                                      label: Text(AppLocalizations.of(context)!
                                          .cancelEvent),
                                      style: TextButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFFC62828),
                                      ),
                                    ),
                                  TextButton.icon(
                                    onPressed: () => _close(r),
                                    icon: const Icon(Icons.lock_outline_rounded,
                                        size: 16),
                                    label: Text(AppLocalizations.of(context)!
                                        .commonClose),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => showDialog<bool>(
                                      context: context,
                                      builder: (_) =>
                                          RequestFormDialog(existing: r),
                                    ),
                                    icon: const Icon(Icons.edit_rounded,
                                        size: 16),
                                    label: Text(AppLocalizations.of(context)!
                                        .commonEdit),
                                  ),
                                ],
                                TextButton.icon(
                                  onPressed: () => _delete(r),
                                  icon: const Icon(Icons.delete_outline_rounded,
                                      size: 16),
                                  label: Text(AppLocalizations.of(context)!
                                      .commonDelete),
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFFC62828),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
