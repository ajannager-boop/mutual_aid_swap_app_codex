import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/demo_listing_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/demo/demo_store.dart';
import '../../core/status.dart';
import '../../core/models/application_model.dart';
import '../../core/models/message_model.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/repositories/message_repository.dart';
import '../../core/connections_logic.dart';
import '../../core/rate_limiter.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../../core/chat_format.dart';
import '../widgets/translatable_text.dart';
import '../widgets/chat_bits.dart';
import '../widgets/presence_bits.dart';
import '../../core/chat_presence.dart';
import '../widgets/empty_state.dart';
import '../widgets/live_name.dart';
import '../widgets/error_state.dart';
import 'request_detail_screen.dart';
import 'chat_screen.dart';

/// Group-activity thread: organizer + accepted participants.
/// Exact meeting details are shared here by choice; the public
/// listing only ever shows the approximate area.
class GroupChatScreen extends ConsumerStatefulWidget {
  final RequestModel request;

  const GroupChatScreen({super.key, required this.request});

  @override
  ConsumerState<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends ConsumerState<GroupChatScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  late RequestModel _req;
  List<ApplicationModel> _apps = const [];
  final Map<String, String> _names = {};
  final Map<String, Future<String>> _nameFutures = {};
  Future<String> _nameFutureOf(String uid) =>
      _nameFutures.putIfAbsent(uid, () => _nameOf(uid));
  final Set<String> _ratedApps = {};
  DateTime? _readMarkedThrough;
  late Stream<List<MessageModel>> _messages;
  List<ChatPresence> _presence = const [];
  StreamSubscription<List<ChatPresence>>? _presenceSub;
  // Repository captured on first use: dispose() must not touch ref.
  MessageRepository? _presenceRepo;
  late final TypingSignal _typing = TypingSignal((typing) {
    if (!DemoStore.instance.presenceEnabled) return;
    _presenceRepo ??= ref.read(messageRepositoryProvider);
    _presenceRepo!.setGroupTyping(_req.id, _uid, _myName, typing);
  });

  Stream<List<MessageModel>> _watch() => ref
      .read(messageRepositoryProvider)
      .watchGroupMessages(widget.request.id, limit: kChatHistoryLimit);

  void _retry() => setState(() => _messages = _watch());

  /// See ChatScreen._markSeen: visible messages are read.
  void _markSeen(List<MessageModel> list) {
    DateTime? latest;
    for (final m in list) {
      if (m.senderId != _uid &&
          (latest == null || m.createdAt.isAfter(latest))) {
        latest = m.createdAt;
      }
    }
    if (latest == null) return;
    if (_readMarkedThrough != null && !_readMarkedThrough!.isBefore(latest)) {
      return;
    }
    _readMarkedThrough = latest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(personalRepositoryProvider).markRead(_uid, 'group_${_req.id}');
      if (DemoStore.instance.presenceEnabled) {
        ref
            .read(messageRepositoryProvider)
            .markGroupReadPresence(_req.id, _uid, _myName);
      }
    });
  }

  StreamSubscription<List<RequestModel>>? _reqSub;
  StreamSubscription<List<ApplicationModel>>? _appSub;

  ApplicationModel? get _myApp {
    for (final a in _apps) {
      if (a.requestId == _req.id && a.applicantId == _uid) return a;
    }
    return null;
  }

  List<String> get _participants => _req.participants.isNotEmpty
      ? _req.participants
      : [_req.ownerId, if (_myApp?.status == ApplicationStatus.active) _uid];

  bool get _isOrganizer => _uid == _req.ownerId;

  /// Composer is only for the organizer and selected participants
  /// who are still in the group. Removed, waitlisted, pending and
  /// non-participant viewers get a read-only thread with an
  /// explanation instead of a composer that fails on send.
  /// Finished group activity: the thread becomes a read-only
  /// archive. New group completions mark the listing completed;
  /// legacy ones are closed with no active participant left (or
  /// my own connection already completed).
  bool get _isArchive {
    if (_req.status == 'completed' || _req.status == 'expired') {
      return true;
    }
    if (_req.status != 'closed') return false;
    if (!_isOrganizer && _myApp?.status == 'completed') return true;
    return _isOrganizer &&
        !_listingApps.any((a) => a.status == ApplicationStatus.active) &&
        _listingApps.any((a) => a.status == 'completed');
  }

  bool get _canWrite {
    if (_isArchive) return false;
    if (_isOrganizer) return _req.isOpen || _req.status == 'closed';
    final status = _myApp?.status;
    return status == ApplicationStatus.active &&
        _participants.contains(_uid) &&
        !DemoStore.instance.isBlocked(_req.ownerId);
  }

  /// From the group archive, "message again" continues 1:1 with
  /// the organizer (participant) or a chosen participant
  /// (organizer), through that connection's reopen flow.
  Future<void> _messageAgain() async {
    if (!_isOrganizer) {
      final app = _myApp;
      if (app == null) return;
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ChatScreen(request: _req, application: app)));
      return;
    }
    final completed =
        _listingApps.where((a) => a.status == 'completed').toList();
    if (completed.isEmpty) return;
    if (completed.length == 1) {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              ChatScreen(request: _req, application: completed.first)));
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(l10n.chatMessageAgain,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
            for (final app in completed)
              ListTile(
                leading: const CircleAvatar(
                    child: Icon(Icons.person_rounded, size: 18)),
                title: FutureBuilder<String>(
                  future: _nameFutureOf(app.applicantId),
                  builder: (ctx, snap) => Text(snap.data ?? '…'),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          ChatScreen(request: _req, application: app)));
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _req = widget.request;
    _messages = _watch();
    ref.read(personalRepositoryProvider).markRead(_uid, 'group_${_req.id}');
    if (DemoStore.instance.presenceEnabled) {
      _presenceSub = ref
          .read(messageRepositoryProvider)
          .watchGroupPresence(_req.id)
          .listen((list) {
        if (mounted) setState(() => _presence = list);
      }, onError: (_) {});
      ref
          .read(messageRepositoryProvider)
          .markGroupReadPresence(_req.id, _uid, _myName);
    }
    _controller.addListener(() {
      if (DemoStore.instance.presenceEnabled && _canWrite) {
        _typing.onTextChanged(_controller.text);
      }
    });
    _reqSub =
        ref.read(requestRepositoryProvider).watchRequests().listen((list) {
      for (final r in list) {
        if (r.id == _req.id && mounted) setState(() => _req = r);
      }
    }, onError: (_) {});
    _appSub = ref
        .read(applicationRepositoryProvider)
        .watchApplications(_uid)
        .listen((list) {
      if (mounted) setState(() => _apps = list);
      _loadRated(list);
    }, onError: (_) {});
  }

  Future<String> _nameOf(String uid) async {
    if (uid == _uid) return _myName;
    if (uid == _req.ownerId) {
      // Live profile name first; ownerName is a creation-time
      // snapshot that goes stale when the owner renames.
      if (!DemoStore.instance.demoMode) {
        try {
          final live =
              await ref.read(userRepositoryProvider).getDisplayName(uid);
          if (live.isNotEmpty) return live;
        } catch (_) {}
      }
      return _req.ownerName;
    }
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
      // Demo seed members have no user docs; sender names cover them.
      name = switch (uid) {
        'seed-demo-5' => 'Jonas B.',
        'seed-demo-group' => 'Elif D.',
        _ => uid.length > 8 ? uid.substring(0, 8) : uid,
      };
    }
    _names[uid] = name;
    return name;
  }

  Future<void> _removeParticipant(String uid, String name) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.removeParticipant),
        content: Text(l10n.removeParticipantBody(name)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.removeParticipant)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    ApplicationModel? app;
    for (final a in _apps) {
      if (a.requestId == _req.id && a.applicantId == uid) app = a;
    }
    if (app != null) {
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(app.id, ApplicationStatus.removed);
    } else {
      await ref.read(requestRepositoryProvider).setParticipants(
          _req.id, _participants.where((p) => p != uid).toList());
    }
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: uid,
          type: NotificationType.participantRemoved,
          actorId: _uid,
          actorName: _myName,
          listingId: _req.id,
          listingTitle: _req.title,
          applicationId: app?.id ?? '',
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.participantRemovedSnack)));
  }

  void _showMembers() {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.members,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final uid in _participants)
                FutureBuilder<String>(
                  future: _nameFutureOf(uid),
                  builder: (ctx, snap) {
                    final name = snap.data ?? '…';
                    ApplicationModel? app;
                    for (final a in _apps) {
                      if (a.requestId == _req.id && a.applicantId == uid) {
                        app = a;
                      }
                    }
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                          child: Text(name.isNotEmpty ? name[0] : '?')),
                      title: Text(name),
                      subtitle: Text(uid == _req.ownerId
                          ? l10n.organizer
                          : app?.status == ApplicationStatus.active
                              ? l10n.statusActive
                              : ''),
                      trailing: (_uid == _req.ownerId && uid != _req.ownerId)
                          ? IconButton(
                              icon: const Icon(Icons.person_remove_rounded),
                              tooltip: l10n.removeParticipant,
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                _removeParticipant(uid, name);
                              },
                            )
                          : null,
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  String get _uid =>
      DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();

  String get _myName => DemoStore.instance.demoMode
      ? DemoStore.instance.profileName
      : (currentFirebaseUser()?.displayName ?? '');

  @override
  void dispose() {
    _reqSub?.cancel();
    _appSub?.cancel();
    _presenceSub?.cancel();
    _typing.dispose();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _sending = false;

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending || !_canWrite) return;
    _sending = true;
    try {
      await _sendInner(text);
    } catch (_) {
      if (mounted && _controller.text.isEmpty) _controller.text = text;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context)!.errorStateHint)));
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> _sendInner(String text) async {
    // Organizer<->sender blocks are also enforced in rules; this
    // covers the organizer-blocked-me case in the UI.
    if (DemoStore.instance.isBlocked(_req.ownerId) && _uid != _req.ownerId) {
      return;
    }
    if (!await RateLimiter.tryAcquire('messages', kMessageLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
      return;
    }
    _controller.clear();
    _typing.stop();
    await ref.read(messageRepositoryProvider).sendGroupMessage(
          requestId: _req.id,
          senderId: _uid,
          senderName: _myName,
          text: text,
        );
    // In-app group message notice, at most one per member per day.
    final day = DateTime.now();
    final stamp =
        '${day.year}${day.month.toString().padLeft(2, '0')}${day.day.toString().padLeft(2, '0')}';
    for (final uid in _participants) {
      if (uid == _uid) continue;
      ref.read(notificationRepositoryProvider).notify(
            recipientId: uid,
            type: NotificationType.groupMessage,
            actorId: _uid,
            actorName: _myName,
            listingId: _req.id,
            listingTitle: _req.title,
            dedupeKey: 'gm_${_req.id}_${uid}_$stamp',
          );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendPhoto() async {
    if (DemoStore.instance.isBlocked(_req.ownerId) && _uid != _req.ownerId) {
      return;
    }
    final bytes = await pickChatPhoto(context);
    if (bytes == null || !mounted) return;
    if (!await RateLimiter.tryAcquire('messages', kMessageLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
      return;
    }
    try {
      await ref.read(messageRepositoryProvider).sendGroupPhotoMessage(
            requestId: _req.id,
            senderId: _uid,
            senderName: _myName,
            bytes: bytes,
          );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context)!.errorStateHint)));
      }
      return;
    }
    final day = DateTime.now();
    final stamp =
        '${day.year}${day.month.toString().padLeft(2, '0')}${day.day.toString().padLeft(2, '0')}';
    for (final uid in _participants) {
      if (uid == _uid) continue;
      ref.read(notificationRepositoryProvider).notify(
            recipientId: uid,
            type: NotificationType.groupMessage,
            actorId: _uid,
            actorName: _myName,
            listingId: _req.id,
            listingTitle: _req.title,
            dedupeKey: 'gm_${_req.id}_${uid}_$stamp',
          );
    }
  }

  Future<void> _sendFile() async {
    if (!_canWrite || _sending) return;
    if (DemoStore.instance.isBlocked(_req.ownerId) && _uid != _req.ownerId) {
      return;
    }
    final file = await pickChatFileWithFeedback(context);
    if (file == null || !mounted) return;
    if (!await RateLimiter.tryAcquire('messages', kMessageLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
      return;
    }
    _sending = true;
    try {
      await ref.read(messageRepositoryProvider).sendGroupFileMessage(
            requestId: _req.id,
            senderId: _uid,
            senderName: _myName,
            file: file,
          );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context)!.errorStateHint)));
      }
      return;
    } finally {
      _sending = false;
    }
    final day = DateTime.now();
    final stamp =
        '${day.year}${day.month.toString().padLeft(2, '0')}${day.day.toString().padLeft(2, '0')}';
    for (final uid in _participants) {
      if (uid == _uid) continue;
      ref.read(notificationRepositoryProvider).notify(
            recipientId: uid,
            type: NotificationType.groupMessage,
            actorId: _uid,
            actorName: _myName,
            listingId: _req.id,
            listingTitle: _req.title,
            dedupeKey: 'gm_${_req.id}_${uid}_$stamp',
          );
    }
  }

  Future<void> _loadRated(List<ApplicationModel> apps) async {
    for (final app in apps) {
      if (app.requestId != _req.id || app.status != 'completed') continue;
      if (_ratedApps.contains(app.id)) continue;
      final rated =
          await ref.read(ratingRepositoryProvider).hasRated(app.id, _uid);
      if (rated && mounted) setState(() => _ratedApps.add(app.id));
    }
  }

  List<ApplicationModel> get _listingApps =>
      _apps.where((a) => a.requestId == _req.id).toList();

  Future<void> _completeEvent() async {
    final l10n = AppLocalizations.of(context)!;
    final active = _listingApps
        .where((a) => a.status == ApplicationStatus.active)
        .toList();
    if (active.isEmpty) return;
    final names = <String, String>{};
    for (final app in active) {
      names[app.id] = await _nameOf(app.applicantId);
    }
    if (!mounted) return;
    final came = active.map((a) => a.id).toSet();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(l10n.whoCameTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.whoCameHint,
                  style: TextStyle(
                      fontSize: 12.5, color: AppColors.mutedOf(context))),
              const SizedBox(height: 8),
              for (final app in active)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(names[app.id] ?? ''),
                  value: came.contains(app.id),
                  onChanged: (v) => setDialogState(() {
                    if (v == true) {
                      came.add(app.id);
                    } else {
                      came.remove(app.id);
                    }
                  }),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.commonCancel)),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.completeEvent)),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final attended = <ApplicationModel>[];
    for (final app in active) {
      if (came.contains(app.id)) {
        attended.add(app);
        await ref
            .read(applicationRepositoryProvider)
            .setStatus(app.id, 'completed');
        ref.read(notificationRepositoryProvider).notify(
              recipientId: app.applicantId,
              type: NotificationType.eventCompleted,
              actorId: _uid,
              actorName: _myName,
              listingId: _req.id,
              listingTitle: _req.title,
              applicationId: app.id,
            );
      } else {
        // No-show: no rating either way, and the notification
        // says "not attended", not "removed from group".
        await ref
            .read(applicationRepositoryProvider)
            .setStatus(app.id, ApplicationStatus.removed);
        ref.read(notificationRepositoryProvider).notify(
              recipientId: app.applicantId,
              type: NotificationType.eventNoShow,
              actorId: _uid,
              actorName: _myName,
              listingId: _req.id,
              listingTitle: _req.title,
              applicationId: app.id,
            );
      }
    }
    // Everyone not selected gets a kind closing note.
    for (final other in _listingApps.where((a) =>
        a.status == ApplicationStatus.pending ||
        a.status == ApplicationStatus.chatting ||
        a.status == ApplicationStatus.waitlisted)) {
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(other.id, ApplicationStatus.notSelected);
      ref.read(notificationRepositoryProvider).notify(
            recipientId: other.applicantId,
            type: NotificationType.notSelected,
            actorId: _uid,
            actorName: _myName,
            listingId: _req.id,
            listingTitle: _req.title,
            applicationId: other.id,
          );
    }
    await ref.read(requestRepositoryProvider).setStatus(_req.id, 'completed');
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.eventCompletedSnack)));
    _showRatingSheet(attended);
  }

  Future<void> _showRatingSheet(List<ApplicationModel> apps) async {
    final l10n = AppLocalizations.of(context)!;
    final targets = <(ApplicationModel, String, String)>[];
    for (final app in apps) {
      if (_ratedApps.contains(app.id)) continue;
      final toUid = _isOrganizer ? app.applicantId : _req.ownerId;
      targets.add((app, toUid, await _nameOf(toUid)));
    }
    if (!mounted || targets.isEmpty) return;
    final stars = <String, int>{};
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_isOrganizer ? l10n.rateParticipants : l10n.rateOrganizer,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(l10n.tapStarsHint,
                    style: TextStyle(
                        fontSize: 12.5, color: AppColors.mutedOf(context))),
                const SizedBox(height: 12),
                for (final (app, _, name) in targets)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        CircleAvatar(
                            child: Text(name.isNotEmpty ? name[0] : '?')),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Text(name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700))),
                        for (var i = 1; i <= 5; i++)
                          IconButton(
                            tooltip: '$i/5',
                            icon: Icon(
                              (stars[app.id] ?? 0) >= i
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: AppColors.amberOf(context),
                            ),
                            onPressed: () =>
                                setSheetState(() => stars[app.id] = i),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(l10n.skipRating),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: stars.isEmpty
                        ? null
                        : () async {
                            for (final (app, toUid, _) in targets) {
                              final value = stars[app.id] ?? 0;
                              if (value == 0) continue;
                              try {
                                await ref
                                    .read(ratingRepositoryProvider)
                                    .addRating(
                                      applicationId: app.id,
                                      requestId: _req.id,
                                      fromUid: _uid,
                                      toUid: toUid,
                                      stars: value,
                                    );
                              } catch (_) {
                                // Already rated: one rating per
                                // connection per rater, by design.
                              }
                              _ratedApps.add(app.id);
                            }
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            if (!mounted) return;
                            setState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(l10n.ratingsSent)));
                          },
                    child: Text(l10n.submitRatings),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    final req = _req;
    return Scaffold(
      appBar: AppBar(
        // Event actions live in the app bar, never above the
        // composer where a stray tap while typing could complete
        // the activity (same rule as 1:1 select). Completing
        // opens the attendance checklist dialog first.
        actions: [
          if (_isOrganizer &&
              _listingApps.any((a) => a.status == ApplicationStatus.active))
            IconButton(
              icon: const Icon(Icons.celebration_rounded),
              tooltip: l10n.completeEvent,
              onPressed: _completeEvent,
            )
          else if (_isOrganizer &&
              _listingApps.any(
                  (a) => a.status == 'completed' && !_ratedApps.contains(a.id)))
            IconButton(
              icon: const Icon(Icons.star_rounded),
              tooltip: l10n.rateParticipants,
              onPressed: () => _showRatingSheet(
                  _listingApps.where((a) => a.status == 'completed').toList()),
            )
          else if (_myApp?.status == 'completed' &&
              !_ratedApps.contains(_myApp!.id))
            IconButton(
              icon: const Icon(Icons.star_rounded),
              tooltip: l10n.rateOrganizer,
              onPressed: () => _showRatingSheet([_myApp!]),
            ),
          if (_isArchive)
            IconButton(
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              tooltip: l10n.chatMessageAgain,
              onPressed: _messageAgain,
            ),
          IconButton(
            icon: const Icon(Icons.groups_rounded),
            tooltip: l10n.members,
            onPressed: _showMembers,
          ),
        ],
        title: Semantics(
          button: true,
          label: req.displayTitle(context),
          child: GestureDetector(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => RequestDetailScreen(request: req),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(req.displayTitle(context),
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                Text(
                  [
                    l10n.groupChat,
                    req.isUnlimited
                        ? l10n.unlimitedBadge
                        : l10n.spotsUpTo(req.capacity),
                  ].join(' · '),
                  style: TextStyle(fontSize: 11, color: muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<MessageModel>>(
              stream: _messages,
              builder: (context, snap) {
                // Messages from people I blocked stay hidden.
                final list = (snap.data ?? const <MessageModel>[])
                    .where((m) =>
                        m.senderId == _uid ||
                        !DemoStore.instance.isBlocked(m.senderId))
                    .toList();
                _markSeen(list);
                if (snap.hasError && list.isEmpty) {
                  return ErrorState(onRetry: _retry);
                }
                if (list.isEmpty) {
                  return Center(
                    child: EmptyState(
                      icon: Icons.groups_rounded,
                      title: l10n.noMessagesYet,
                      hint: l10n.groupActivityHint,
                    ),
                  );
                }
                final separators = chatSeparators(
                    list.map((m) => m.createdAt).toList(), DateTime.now());
                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(16),
                  itemCount: list.length,
                  itemBuilder: (ctx, i) {
                    final m = list[i];
                    final mine = m.senderId == _uid;
                    final separator = separators[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (separator != null)
                          ChatSeparatorLabel(separator: separator),
                        Align(
                          alignment: mine
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Semantics(
                            hint: l10n.messageActionsHint,
                            child: GestureDetector(
                              onLongPress: () => showMessageActions(
                                context,
                                message: m,
                                listingId: _req.id,
                                reporterId: _uid,
                                scope: 'group',
                                scopeId: _req.id,
                              ),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                constraints: BoxConstraints(
                                    maxWidth:
                                        MediaQuery.of(context).size.width *
                                            0.78),
                                decoration: BoxDecoration(
                                  color: mine ? AppColors.primary : surface,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (!mine)
                                      LiveName(
                                        uid: m.senderId,
                                        fallback: m.senderName,
                                        builder: (senderName) => senderName
                                                .isEmpty
                                            ? const SizedBox.shrink()
                                            : Padding(
                                                padding: const EdgeInsets.only(
                                                    bottom: 3),
                                                child: Text(senderName,
                                                    style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color:
                                                            AppColors.primaryOf(
                                                                context))),
                                              ),
                                      ),
                                    if (m.isPhoto)
                                      ChatPhotoBubble(messageId: m.id)
                                    else if (m.isFile)
                                      ChatFileBubble(message: m, mine: mine)
                                    else if (mine ||
                                        !DemoStore.instance.translateMessages)
                                      LinkifiedText(
                                        text: m.text,
                                        style: TextStyle(
                                            color: mine ? Colors.white : text,
                                            fontSize: 14,
                                            height: 1.4),
                                        linkColor: mine
                                            ? Colors.white
                                            : AppColors.primaryOf(context),
                                      )
                                    else
                                      TranslatableText(
                                        original: m.text,
                                        messageId: m.id,
                                        style: TextStyle(
                                            color: text,
                                            fontSize: 14,
                                            height: 1.4),
                                        mutedColor: muted,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (DemoStore.instance.presenceEnabled &&
                            mine &&
                            i == list.length - 1)
                          SeenLine(
                            group: true,
                            seenBy: seenByCount(_presence, _uid, m.createdAt),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          if (DemoStore.instance.presenceEnabled)
            TypingIndicator(presence: _presence, selfUid: _uid),
          if (_isArchive)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.softOf(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderOf(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.inventory_2_outlined,
                          size: 17, color: AppColors.primaryOf(context)),
                      const SizedBox(width: 6),
                      Text(l10n.chatArchiveTitle,
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryOf(context))),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(l10n.groupChatArchiveNote,
                      style: TextStyle(
                          fontSize: 12.5, height: 1.35, color: muted)),
                ],
              ),
            )
          else if (!_canWrite)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Icon(Icons.lock_outline_rounded, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(l10n.groupComposerClosed,
                        style: TextStyle(fontSize: 12.5, color: muted)),
                  ),
                ],
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l10n.sendPhoto,
                    icon: const Icon(Icons.photo_outlined),
                    onPressed: _canWrite ? _sendPhoto : null,
                  ),
                  IconButton(
                    tooltip: l10n.sendFile,
                    icon: const Icon(Icons.attach_file_rounded),
                    onPressed: _canWrite ? _sendFile : null,
                  ),
                  Expanded(
                    child: TextField(
                      enabled: _canWrite,
                      controller: _controller,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: l10n.writeMessageHint,
                        filled: true,
                        fillColor: surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: l10n.sendMessage,
                    child: FilledButton(
                      onPressed: _canWrite ? _send : null,
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        padding: const EdgeInsets.all(14),
                      ),
                      child: const Icon(Icons.send_rounded, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
