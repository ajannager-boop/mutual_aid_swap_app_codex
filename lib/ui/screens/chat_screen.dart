import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../widgets/elver_feed.dart';
import '../../core/chat_meeting.dart';
import '../widgets/chat_meeting.dart';
import '../../core/demo_listing_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/demo/demo_store.dart';
import '../../core/status.dart';
import '../../core/models/application_model.dart';
import '../../core/models/message_model.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/repositories/message_repository.dart';
import '../../core/application_flow.dart';
import '../../core/connections_logic.dart';
import '../../core/rate_limiter.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/thread_history.dart';
import '../widgets/translatable_text.dart';
import '../widgets/chat_bits.dart';
import '../widgets/presence_bits.dart';
import '../../core/chat_presence.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_state.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/safety_menu.dart';
import 'public_profile_screen.dart';
import 'request_detail_screen.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final RequestModel request;
  final ApplicationModel application;

  const ChatScreen({
    super.key,
    required this.request,
    required this.application,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  late String _status = widget.application.status;
  bool _completing = false;
  late ApplicationModel _app = widget.application;
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  DateTime? _readMarkedThrough;
  late Stream<List<MessageModel>> _messages;
  StreamSubscription<List<ApplicationModel>>? _appSub;
  String _partnerName = '';
  int _activeCount = 0;
  List<ChatPresence> _presence = const [];
  StreamSubscription<List<ChatPresence>>? _presenceSub;
  // Repository captured on first use: dispose() must not touch ref.
  MessageRepository? _presenceRepo;
  late final TypingSignal _typing = TypingSignal((typing) {
    if (!DemoStore.instance.presenceEnabled) return;
    _presenceRepo ??= ref.read(messageRepositoryProvider);
    _presenceRepo!.setChatTyping(widget.application.id, _uid, _myName, typing);
  });

  String get _myName => DemoStore.instance.demoMode
      ? DemoStore.instance.profileName
      : (currentFirebaseUser()?.displayName ?? '');
  DateTime? _lastPartnerActivity;

  Stream<List<MessageModel>> _watch() => ref
      .read(messageRepositoryProvider)
      .watchMessages(widget.application.id, limit: kChatHistoryLimit);

  void _retry() => setState(() => _messages = _watch());

  /// Messages arriving while this screen is open are read by
  /// definition; advance readState so leaving does not resurrect
  /// an unread badge for messages already seen.
  void _markSeen(List<MessageModel> list) {
    DateTime? latest;
    for (final m in list) {
      if (m.senderId == _otherUid &&
          (_lastPartnerActivity == null ||
              m.createdAt.isAfter(_lastPartnerActivity!))) {
        // Field update only; the StreamBuilder rebuild that
        // delivered this list renders the header with it.
        _lastPartnerActivity = m.createdAt;
      }
    }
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
      ref
          .read(personalRepositoryProvider)
          .markRead(_uid, widget.application.id);
      if (DemoStore.instance.presenceEnabled) {
        ref
            .read(messageRepositoryProvider)
            .markChatReadPresence(widget.application.id, _uid, _myName);
      }
    });
  }

  String get _uid {
    if (DemoStore.instance.demoMode) return DemoStore.demoUid;
    return currentFirebaseUid();
  }

  bool get _isOwner => _uid == widget.application.ownerId;
  String get _otherUid =>
      _isOwner ? widget.application.applicantId : widget.application.ownerId;
  bool get _otherBlocked => DemoStore.instance.isBlocked(_otherUid);
  bool get _canWrite =>
      !_otherBlocked && isChatWritable(_status, _app.chatReopenState);

  bool get _isArchive => isChatArchive(_status, _app.chatReopenState);

  /// Select lives in the app bar (not above the input, where it was
  /// an accidental-tap risk) and always asks first, spelling out
  /// the capacity / waitlist effect.
  Future<void> _confirmSelect() async {
    final l10n = AppLocalizations.of(context)!;
    final capacity = widget.request.capacity;
    final lastSpot = capacity > 0 && _activeCount + 1 >= capacity;
    final name = _partnerName.isEmpty ? l10n.userFallback : _partnerName;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.person_add_alt_1_rounded),
        title: Text(l10n.selectPerson),
        content: Text(capacity == 0
            ? l10n.selectConfirmUnlimited(name)
            : lastSpot
                ? l10n.selectConfirmLastSpot(name, capacity)
                : l10n.selectConfirmBody(name, capacity, _activeCount)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.how_to_reg_rounded, size: 18),
            label: Text(l10n.selectPerson),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await _select();
  }

  /// Owner selects this person from the chat. Filling the last
  /// spot moves everyone else to the waitlist with a notification.
  Future<void> _select() async {
    final l10n = AppLocalizations.of(context)!;
    final apps = await ref
        .read(applicationRepositoryProvider)
        .watchApplications(_uid)
        .first;
    final mine = apps.where((a) => a.requestId == widget.request.id);
    final active =
        mine.where((a) => a.status == ApplicationStatus.active).length;
    if (widget.request.capacity > 0 && active >= widget.request.capacity) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.groupFull)));
      return;
    }
    try {
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(widget.application.id, ApplicationStatus.active);
    } on CapacityFullException {
      // Lost the race for the last spot (selection is transactional).
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.groupFull)));
      return;
    }
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: widget.application.applicantId,
          type: NotificationType.applicationAccepted,
          actorId: _uid,
          actorName: widget.request.ownerName,
          listingId: widget.request.id,
          listingTitle: widget.request.title,
          applicationId: widget.application.id,
        );
    var movedToWaitlist = false;
    if (widget.request.capacity > 0 && active + 1 >= widget.request.capacity) {
      for (final other in mine.where((a) =>
          a.id != widget.application.id &&
          (a.status == ApplicationStatus.pending ||
              a.status == ApplicationStatus.chatting))) {
        movedToWaitlist = true;
        await ref
            .read(applicationRepositoryProvider)
            .setStatus(other.id, ApplicationStatus.waitlisted);
        await ref.read(notificationRepositoryProvider).notify(
              recipientId: other.applicantId,
              type: NotificationType.notSelected,
              actorId: _uid,
              actorName: widget.request.ownerName,
              listingId: widget.request.id,
              listingTitle: widget.request.title,
              applicationId: other.id,
            );
      }
    }
    if (!mounted) return;
    setState(() => _status = ApplicationStatus.active);
    // Waitlist wording only when this selection filled the last
    // spot AND actually moved others; chatting with up to 5
    // people keeps the listing open with no waitlist.
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(movedToWaitlist
            ? l10n.selectedSnack
            : l10n.connectionAcceptedTitle)));
  }

  @override
  void initState() {
    super.initState();
    _messages = _watch();
    ref.read(personalRepositoryProvider).markRead(_uid, widget.application.id);
    if (DemoStore.instance.presenceEnabled) {
      _presenceSub = ref
          .read(messageRepositoryProvider)
          .watchChatPresence(widget.application.id)
          .listen((list) {
        if (mounted) setState(() => _presence = list);
      }, onError: (_) {});
      ref
          .read(messageRepositoryProvider)
          .markChatReadPresence(widget.application.id, _uid, _myName);
    }
    _controller.addListener(() {
      if (DemoStore.instance.presenceEnabled && _canWrite) {
        _typing.onTextChanged(_controller.text);
      }
    });
    _partnerName = _isOwner ? '' : widget.request.ownerName;
    _loadPartnerName();
    // Live status + capacity: the constructor snapshot goes stale
    // when the other side selects/waitlists/completes, and Select
    // must disable once the listing is full.
    _appSub = ref
        .read(applicationRepositoryProvider)
        .watchApplications(_uid)
        .listen((apps) {
      if (!mounted) return;
      var active = 0;
      ApplicationModel? live;
      for (final a in apps) {
        if (a.requestId != widget.request.id) continue;
        if (a.status == ApplicationStatus.active) active++;
        if (a.id == widget.application.id) live = a;
      }
      setState(() {
        _activeCount = active;
        if (live != null) {
          _status = live.status;
          _app = live;
        }
      });
    }, onError: (_) {});
  }

  Future<void> _loadPartnerName() async {
    if (_partnerName.isNotEmpty) return;
    try {
      final user = await ref.read(userRepositoryProvider).getUser(_otherUid);
      if (mounted && user != null && user.name.isNotEmpty) {
        setState(() => _partnerName = user.name);
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _partnerName = switch (_otherUid) {
        'seed-demo-7' => 'Ayşe K.',
        'seed-demo-5' => 'Jonas B.',
        'seed-demo-group' => 'Elif D.',
        _ => AppLocalizations.of(context)?.userFallback ?? '',
      };
    });
  }

  String _statusLine(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final status = switch (_status) {
      ApplicationStatus.pending => l10n.statusPending,
      ApplicationStatus.chatting => l10n.statusChatting,
      ApplicationStatus.active => l10n.statusActive,
      ApplicationStatus.waitlisted => l10n.waitlisted,
      'completed' => l10n.completed,
      ApplicationStatus.notSelected => l10n.statusNotSelected,
      ApplicationStatus.rejected => l10n.statusRejected,
      ApplicationStatus.withdrawn => l10n.statusWithdrawn,
      ApplicationStatus.removed => l10n.notifParticipantRemovedTitle,
      _ => _status,
    };
    // Honest activity only: last message from the partner in this
    // thread, never a fake "Online" presence.
    final last = _lastPartnerActivity;
    if (last == null) return status;
    final diff = DateTime.now().difference(last);
    final ago = diff.inMinutes < 1
        ? l10n.timeNow
        : diff.inMinutes < 60
            ? l10n.minutesAgo(diff.inMinutes)
            : diff.inHours < 24
                ? l10n.hoursAgo(diff.inHours)
                : l10n.daysAgo(diff.inDays);
    return '$status · $ago';
  }

  @override
  void dispose() {
    _appSub?.cancel();
    _presenceSub?.cancel();
    _typing.dispose();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _sending = false;

  void _insert(String draft) {
    if (!_canWrite || _sending) return;
    final old = _controller.text;
    final next = old.isEmpty ? draft : '$old\n$draft';
    if (next.length > 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.meetLong)));
      return;
    }
    _controller.value = TextEditingValue(
        text: next, selection: TextSelection.collapsed(offset: next.length));
  }

  Future<void> _suggest([ChatMeeting? previous]) async {
    if (!_canWrite || _sending) return;
    final result = await showModalBottomSheet<ChatMeeting>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: feedSurface(context),
        constraints: const BoxConstraints(maxWidth: 510),
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        builder: (_) => MeetingEditor(previous: previous));
    if (!mounted || result == null) return;
    _insert(result.message(AppLocalizations.of(context)!.meetTitle));
  }

  Widget _shortcuts(AppLocalizations t) {
    final ink = feedForeground(context);
    return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: [
          FilledButton.icon(
              onPressed: () => _suggest(),
              icon: const Icon(Icons.calendar_month_outlined, size: 17),
              label: Text(t.meetSuggest),
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xff105b49),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 13))),
          for (final reply in [t.meetWhen, t.meetOnWay, t.meetThanks])
            Padding(
                padding: const EdgeInsetsDirectional.only(start: 7),
                child: ActionChip(
                    label: Text(reply, style: TextStyle(color: ink)),
                    backgroundColor: AppColors.softOf(context),
                    shape: const StadiumBorder(),
                    side: BorderSide.none,
                    onPressed: () => _insert(reply))),
        ]));
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || !_canWrite || _sending) return;
    if (text.length > 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.meetLong)));
      return;
    }
    _sending = true;
    try {
      await _sendInner(text);
    } catch (_) {
      // Never lose the typed message on a failed send.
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
    if (!await RateLimiter.tryAcquire('messages', kMessageLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
      return;
    }
    if (!mounted || !_canWrite || _controller.text.trim() != text) return;
    _controller.clear();
    _typing.stop();
    await ref.read(messageRepositoryProvider).sendMessage(
          applicationId: widget.application.id,
          senderId: _uid,
          text: text,
        );
    final otherUid = _uid == widget.application.ownerId
        ? widget.application.applicantId
        : widget.application.ownerId;
    final now = DateTime.now();
    final day =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: otherUid,
          type: NotificationType.messageReceived,
          actorId: _uid,
          actorName: currentFirebaseUser()?.displayName ??
              DemoStore.instance.profileName,
          listingId: widget.request.id,
          listingTitle: widget.request.title,
          applicationId: widget.application.id,
          dedupeKey: 'msg_${widget.application.id}_${otherUid}_$day',
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendPhoto() async {
    if (!_canWrite) return;
    final bytes = await pickChatPhoto(context);
    if (bytes == null || !mounted) return;
    if (!await RateLimiter.tryAcquire('messages', kMessageLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
      return;
    }
    try {
      await ref.read(messageRepositoryProvider).sendPhotoMessage(
            applicationId: widget.application.id,
            senderId: _uid,
            bytes: bytes,
          );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context)!.errorStateHint)));
      }
      return;
    }
    final otherUid = _uid == widget.application.ownerId
        ? widget.application.applicantId
        : widget.application.ownerId;
    final now = DateTime.now();
    final day =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: otherUid,
          type: NotificationType.messageReceived,
          actorId: _uid,
          actorName: currentFirebaseUser()?.displayName ??
              DemoStore.instance.profileName,
          listingId: widget.request.id,
          listingTitle: widget.request.title,
          applicationId: widget.application.id,
          dedupeKey: 'msg_${widget.application.id}_${otherUid}_$day',
        );
  }

  Future<void> _sendFile() async {
    if (!_canWrite || _sending) return;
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
      await ref.read(messageRepositoryProvider).sendFileMessage(
            applicationId: widget.application.id,
            senderId: _uid,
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
    final otherUid = _uid == widget.application.ownerId
        ? widget.application.applicantId
        : widget.application.ownerId;
    final now = DateTime.now();
    final day =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: otherUid,
          type: NotificationType.messageReceived,
          actorId: _uid,
          actorName: currentFirebaseUser()?.displayName ??
              DemoStore.instance.profileName,
          listingId: widget.request.id,
          listingTitle: widget.request.title,
          applicationId: widget.application.id,
          dedupeKey: 'msg_${widget.application.id}_${otherUid}_$day',
        );
  }

  String get _myDisplayName =>
      currentFirebaseUser()?.displayName ?? DemoStore.instance.profileName;

  Future<void> _notifyReopen(String type) async {
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: _otherUid,
          type: type,
          actorId: _uid,
          actorName: _myDisplayName,
          listingId: widget.request.id,
          listingTitle: widget.request.title,
          applicationId: widget.application.id,
        );
  }

  Future<void> _requestReopen() async {
    final l10n = AppLocalizations.of(context)!;
    if (_otherBlocked) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.blockedChatNote)));
      return;
    }
    if (!await RateLimiter.tryAcquire('chat_reopen', kChatReopenLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.rateLimitReached)));
      return;
    }
    try {
      await ref
          .read(applicationRepositoryProvider)
          .requestChatReopen(widget.application.id, _uid);
      await _notifyReopen(NotificationType.chatReopenRequest);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.errorStateHint)));
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _app = _app.copyWith(
        chatReopenState: ChatReopenState.requested,
        chatReopenRequestedBy: _uid,
        chatReopenRequestedAt: DateTime.now(),
      );
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.chatReopenSentSnack)));
  }

  /// Archive actions (accept/decline/message again) live in the
  /// app-bar menu and ask first; nothing actionable sits near
  /// the composer.
  Future<void> _confirmArchiveAction(String action) async {
    final l10n = AppLocalizations.of(context)!;
    final (title, body) = switch (action) {
      'accept' => (l10n.chatReopenAccept, l10n.chatArchiveNote),
      'decline' => (l10n.chatReopenDecline, l10n.chatReopenDeclinedNote),
      _ => (l10n.chatMessageAgain, l10n.chatArchiveNote),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(title)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    switch (action) {
      case 'accept':
        await _respondReopen(true);
      case 'decline':
        await _respondReopen(false);
      default:
        await _requestReopen();
    }
  }

  Future<void> _respondReopen(bool accept) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref
          .read(applicationRepositoryProvider)
          .respondChatReopen(widget.application.id, _uid, accept: accept);
      await _notifyReopen(accept
          ? NotificationType.chatReopenAccepted
          : NotificationType.chatReopenDeclined);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.errorStateHint)));
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _app = _app.copyWith(
          chatReopenState:
              accept ? ChatReopenState.open : ChatReopenState.declined);
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            accept ? l10n.chatReopenedSnack : l10n.chatReopenDeclinedSnack)));
  }

  Future<void> _deleteArchive() async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.chatArchiveDeleteTitle),
        content: Text(l10n.chatArchiveDeleteBody),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.commonDelete)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref
          .read(applicationRepositoryProvider)
          .hideChatArchive(widget.application.id, _uid);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.errorStateHint)));
      }
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.chatArchiveDeletedSnack)));
    Navigator.of(context).pop();
  }

  /// Completed connection: read-only archive banner with the
  /// reopen flow (request / accept / decline) and own-view delete.
  Widget _archiveBanner() {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    final state = _app.chatReopenState;
    final requestedByMe = _app.chatReopenRequestedBy == _uid;
    final canAsk = canRequestChatReopen(
      status: _status,
      chatReopenState: state,
      requestedAt: _app.chatReopenRequestedAt,
    );
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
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
          Text(
            state == ChatReopenState.requested && requestedByMe
                ? l10n.chatReopenRequestSent
                : state == ChatReopenState.requested
                    ? l10n.chatReopenIncoming(
                        _partnerName.isEmpty ? l10n.userFallback : _partnerName)
                    : state == ChatReopenState.declined && !canAsk
                        ? l10n.chatReopenDeclinedNote
                        : l10n.chatArchiveNote,
            style: TextStyle(fontSize: 12.5, height: 1.35, color: muted),
          ),
          // Actions are in the app-bar archive menu (with
          // confirmations), not in this banner.
        ],
      ),
    );
  }

  Future<void> _complete() async {
    if (_completing || _status != ApplicationStatus.active) return;
    var comment = "";
    var selected = 0;
    final stars = await showDialog<int>(
      context: context,
      builder: (ctx) {
        // No pre-selected stars: rating must be an explicit tap,
        // and completing without a rating is a first-class choice.
        return StatefulBuilder(
          builder: (ctx, setSt) => AlertDialog(
            scrollable: true,
            backgroundColor: feedSurface(ctx),
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(AppLocalizations.of(ctx)!.completeHelpTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.softOf(ctx),
                      borderRadius: BorderRadius.circular(14)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.request.displayTitle(ctx),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: AppColors.textOf(ctx),
                                fontWeight: FontWeight.w800)),
                        const SizedBox(height: 5),
                        Text(
                            widget.request.capacity == 1
                                ? AppLocalizations.of(ctx)!.finishSingle
                                : AppLocalizations.of(ctx)!.finishGroup,
                            style: TextStyle(
                                color: AppColors.textOf(ctx),
                                fontSize: 13,
                                height: 1.4)),
                      ]),
                ),
                const SizedBox(height: 16),
                Text(AppLocalizations.of(ctx)!.howWasExperience),
                const SizedBox(height: 4),
                Text(AppLocalizations.of(ctx)!.ratingPickStars,
                    style: TextStyle(
                        fontSize: 12.5, color: AppColors.mutedOf(ctx))),
                const SizedBox(height: 10),
                Row(
                  children: List.generate(5, (i) {
                    return Expanded(
                        child: Semantics(
                            selected: selected == i + 1,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: '${i + 1}/5',
                              icon: Icon(
                                i < selected
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                color: AppColors.amberOf(ctx),
                                size: 30,
                              ),
                              onPressed: () => setSt(() => selected = i + 1),
                            )));
                  }),
                ),
                const SizedBox(height: 10),
                if (selected > 0)
                  TextField(
                    onChanged: (v) => comment = v,
                    maxLength: 300,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: AppLocalizations.of(ctx)!.ratingCommentHint,
                      counterText: '',
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(AppLocalizations.of(ctx)!.commonCancel)),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, -1),
                  child: Text(AppLocalizations.of(ctx)!.skipRating)),
              FilledButton(
                  onPressed:
                      selected == 0 ? null : () => Navigator.pop(ctx, selected),
                  child: Text(AppLocalizations.of(ctx)!.commonComplete)),
            ],
          ),
        );
      },
    );
    if (stars == null || !mounted || _status != ApplicationStatus.active) {
      return;
    }
    setState(() => _completing = true);
    var completed = false;
    final actor = _uid;
    final actorName =
        currentFirebaseUser()?.displayName ?? DemoStore.instance.profileName;
    final connection = widget.application;
    final listing = widget.request;
    try {
      final applicationRepo = ref.read(applicationRepositoryProvider);
      final requestRepo = ref.read(requestRepositoryProvider);
      final notificationRepo = ref.read(notificationRepositoryProvider);
      final ratingRepo = ref.read(ratingRepositoryProvider);
      await applicationRepo.setStatus(
          connection.id, ApplicationStatus.completed);
      completed = true;
      if (listing.capacity == 1) {
        await requestRepo.setStatus(listing.id, 'completed');
        // Everyone else gets a kind closing note, not silence.
        try {
          final apps = await applicationRepo.watchApplications(actor).first;
          for (final other in apps.where((a) =>
              a.requestId == listing.id &&
              a.id != connection.id &&
              (a.status == ApplicationStatus.pending ||
                  a.status == ApplicationStatus.chatting ||
                  a.status == ApplicationStatus.waitlisted))) {
            await applicationRepo.setStatus(
                other.id, ApplicationStatus.notSelected);
            await notificationRepo.notify(
              recipientId: other.applicantId,
              type: NotificationType.notSelected,
              actorId: actor,
              actorName: listing.ownerName,
              listingId: listing.id,
              listingTitle: listing.title,
              applicationId: other.id,
            );
          }
        } catch (_) {}
      }
      // Rate the other party, never yourself. stars == -1 means the
      // user explicitly skipped rating; completion still counts.
      final otherUid = actor == connection.ownerId
          ? connection.applicantId
          : connection.ownerId;
      if (stars > 0) {
        await ratingRepo.addRating(
          applicationId: connection.id,
          requestId: listing.id,
          fromUid: actor,
          toUid: otherUid,
          stars: stars,
          comment: comment.trim(),
        );
      }
      await notificationRepo.notify(
        recipientId: otherUid,
        type: NotificationType.helpCompleted,
        actorId: actor,
        actorName: actorName,
        listingId: listing.id,
        listingTitle: listing.title,
        applicationId: connection.id,
        stars: stars > 0 ? stars : 0,
      );
    } catch (_) {
      if (!mounted) return;
      final t = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(completed ? t.finishPartial : t.finishError)));
      if (completed && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).maybePop();
      }
      return;
    } finally {
      if (mounted) setState(() => _completing = false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content:
              Text(AppLocalizations.of(context)!.connectionCompletedThanks)),
    );
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final surface = AppColors.surfaceOf(context);
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    return Scaffold(
      backgroundColor: kIsWeb ? feedSurface(context) : null,
      appBar: AppBar(
        centerTitle: kIsWeb ? false : null,
        titleSpacing: kIsWeb ? 0 : null,
        backgroundColor: kIsWeb ? surface : null,
        foregroundColor: kIsWeb ? feedForeground(context) : null,
        toolbarHeight: kIsWeb ? 70 : null,
        title: Column(
          crossAxisAlignment:
              kIsWeb ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            Semantics(
              button: true,
              label: _partnerName.isEmpty
                  ? AppLocalizations.of(context)!.chat
                  : AppLocalizations.of(context)!.chatWithPartner(_partnerName),
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PublicProfileScreen(
                        uid: _otherUid, fallbackName: _partnerName),
                  ),
                ),
                child: Text(
                  _partnerName.isEmpty
                      ? AppLocalizations.of(context)!.chat
                      : kIsWeb
                          ? _partnerName
                          : AppLocalizations.of(context)!
                              .chatWithPartner(_partnerName),
                  style: const TextStyle(
                      fontSize: kIsWeb ? 18 : 15, fontWeight: FontWeight.w700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Semantics(
              button: true,
              label:
                  '${widget.request.displayTitle(context)} · ${_statusLine(context)}',
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        RequestDetailScreen(request: widget.request),
                  ),
                ),
                child: Text(
                  '${widget.request.displayTitle(context)} · ${_statusLine(context)}',
                  style: TextStyle(
                    fontSize: kIsWeb ? 13 : 11,
                    color: AppColors.primaryOf(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (_isOwner && _status == ApplicationStatus.chatting)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.icon(
                onPressed: widget.request.capacity > 0 &&
                        _activeCount >= widget.request.capacity
                    ? null
                    : _confirmSelect,
                icon: const Icon(Icons.how_to_reg_rounded, size: 17),
                label: Text(widget.request.capacity > 0 &&
                        _activeCount >= widget.request.capacity
                    ? AppLocalizations.of(context)!.groupFull
                    : AppLocalizations.of(context)!.selectPerson),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                ),
              ),
            ),
          if (_status == ApplicationStatus.active)
            Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Tooltip(
                    message: l10n.completeAndRateTooltip,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10)),
                      onPressed: _completing ? null : _complete,
                      icon: const Icon(Icons.task_alt_rounded, size: 17),
                      label: Text(l10n.commonComplete),
                    ))),
          if (_isArchive)
            PopupMenuButton<String>(
              icon: const Icon(Icons.inventory_2_outlined),
              tooltip: l10n.chatArchiveTitle,
              onSelected: (action) {
                if (action == 'delete') {
                  _deleteArchive();
                } else {
                  _confirmArchiveAction(action);
                }
              },
              itemBuilder: (ctx) {
                final state = _app.chatReopenState;
                final requestedByMe = _app.chatReopenRequestedBy == _uid;
                final canAsk = canRequestChatReopen(
                  status: _status,
                  chatReopenState: state,
                  requestedAt: _app.chatReopenRequestedAt,
                );
                return [
                  if (state == ChatReopenState.requested && !requestedByMe) ...[
                    PopupMenuItem(
                      value: 'accept',
                      enabled: !_otherBlocked,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.mark_chat_read_outlined),
                        title: Text(l10n.chatReopenAccept),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'decline',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.mark_chat_unread_outlined),
                        title: Text(l10n.chatReopenDecline),
                      ),
                    ),
                  ] else if (canAsk && state != ChatReopenState.requested)
                    PopupMenuItem(
                      value: 'request',
                      enabled: !_otherBlocked,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.chat_bubble_outline_rounded),
                        title: Text(l10n.chatMessageAgain),
                      ),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.delete_outline_rounded),
                      title: Text(l10n.chatArchiveDelete),
                    ),
                  ),
                ];
              },
            ),
          SafetyMenu(
            listingId: widget.request.id,
            ownerId: _uid == widget.request.ownerId
                ? widget.application.applicantId
                : widget.request.ownerId,
            ownerName: _uid == widget.request.ownerId
                ? AppLocalizations.of(context)!.userFallback
                : widget.request.ownerName,
            reporterId: _uid,
            onBlocked: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(
                  maxWidth: kIsWeb ? 840 : double.infinity),
              child: Column(
                children: [
                  if (widget.application.intro.isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.softOf(context),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.borderOf(context)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppLocalizations.of(context)!.partnerIntroLabel,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primaryOf(context)),
                          ),
                          const SizedBox(height: 4),
                          if (DemoStore.instance.translateMessages)
                            TranslatableText(
                              original: widget.application.intro,
                              style: TextStyle(
                                  fontSize: 13, height: 1.4, color: text),
                              mutedColor: muted,
                            )
                          else
                            Text(widget.application.intro,
                                style: TextStyle(
                                    fontSize: 13, height: 1.4, color: text)),
                        ],
                      ),
                    ),
                  if (_isArchive) _archiveBanner(),
                  Expanded(
                    child: StreamBuilder<List<MessageModel>>(
                      stream: _messages,
                      builder: (context, snap) {
                        final list = snap.data ?? const <MessageModel>[];

                        if (snap.hasError && list.isEmpty) {
                          return ErrorState(onRetry: _retry);
                        }
                        if (list.isEmpty) {
                          return Center(
                            child: EmptyState(
                              icon: Icons.chat_bubble_outline_rounded,
                              title:
                                  AppLocalizations.of(context)!.noMessagesYet,
                            ),
                          );
                        }

                        return ThreadHistory(
                          uid: _uid,
                          messages: list,
                          controller: _scrollController,
                          onSeen: _markSeen,
                          bubble: (context, m, separator, isLatest) {
                            final mine = m.senderId == _uid;
                            final meeting = m.kind == 'text'
                                ? ChatMeeting.parse(m.text, meetingTitles)
                                : null;
                            final reply = !mine &&
                                isLatest &&
                                _canWrite &&
                                m.senderId == _otherUid;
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
                                    hint: AppLocalizations.of(context)!
                                        .messageActionsHint,
                                    child: GestureDetector(
                                      onLongPress: () => showMessageActions(
                                        context,
                                        message: m,
                                        listingId: widget.request.id,
                                        reporterId: _uid,
                                        scope: 'application',
                                        scopeId: widget.application.id,
                                      ),
                                      child: Container(
                                        margin:
                                            const EdgeInsets.only(bottom: 10),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 10),
                                        constraints: BoxConstraints(
                                          maxWidth: kIsWeb
                                              ? (MediaQuery.sizeOf(context)
                                                          .width *
                                                      .80)
                                                  .clamp(0.0, 620.0)
                                              : MediaQuery.of(context)
                                                      .size
                                                      .width *
                                                  0.75,
                                        ),
                                        decoration: BoxDecoration(
                                          color: mine
                                              ? (kIsWeb
                                                  ? const Color(0xff105b49)
                                                  : AppColors.primary)
                                              : surface,
                                          border: !mine && kIsWeb
                                              ? Border.all(
                                                  color: AppColors.borderOf(
                                                      context))
                                              : null,
                                          borderRadius: BorderRadius.only(
                                            topLeft: const Radius.circular(18),
                                            topRight: const Radius.circular(18),
                                            bottomLeft:
                                                Radius.circular(mine ? 18 : 4),
                                            bottomRight:
                                                Radius.circular(mine ? 4 : 18),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (m.isPhoto)
                                              ChatPhotoBubble(messageId: m.id)
                                            else if (m.isFile)
                                              ChatFileBubble(
                                                  message: m, mine: mine)
                                            else if (meeting != null)
                                              MeetingBubble(
                                                  meeting: meeting,
                                                  mine: mine,
                                                  agree: reply
                                                      ? () {
                                                          if (!meeting.start
                                                              .isAfter(DateTime
                                                                  .now())) {
                                                            ScaffoldMessenger
                                                                    .of(context)
                                                                .showSnackBar(SnackBar(
                                                                    content:
                                                                        Text(l10n
                                                                            .meetFuture)));
                                                            return;
                                                          }
                                                          _insert(
                                                              '${l10n.meetConfirm}\n${meeting.stamp}\n📍 ${meeting.place}');
                                                        }
                                                      : null,
                                                  alternative: reply
                                                      ? () => _suggest(meeting)
                                                      : null)
                                            else if (!mine &&
                                                DemoStore
                                                    .instance.translateMessages)
                                              TranslatableText(
                                                key: ValueKey('tr-${m.id}'),
                                                original: m.text,
                                                messageId: m.id,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  height: 1.35,
                                                  color: text,
                                                ),
                                                mutedColor: muted,
                                              )
                                            else
                                              LinkifiedText(
                                                text: m.text,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  height: 1.35,
                                                  color: mine
                                                      ? Colors.white
                                                      : text,
                                                ),
                                                linkColor: mine
                                                    ? Colors.white
                                                    : AppColors.primary,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (DemoStore.instance.presenceEnabled &&
                                    mine &&
                                    isLatest)
                                  SeenLine(
                                    seenBy: seenByCount(
                                        _presence, _uid, m.createdAt),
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
                  if (_canWrite && MediaQuery.viewInsetsOf(context).bottom == 0)
                    _shortcuts(l10n),
                  if (!_canWrite && !_isArchive)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                          _otherBlocked
                              ? AppLocalizations.of(context)!.blockedChatNote
                              : _status == ApplicationStatus.waitlisted
                                  ? AppLocalizations.of(context)!
                                      .ownStatusWaitlisted
                                  : AppLocalizations.of(context)!
                                      .chatClosedNote,
                          style: TextStyle(fontSize: 12.5, color: muted)),
                    ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                          kIsWeb ? 4 : 16, 8, kIsWeb ? 10 : 16, 12),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: AppLocalizations.of(context)!.sendPhoto,
                            icon: const Icon(Icons.photo_outlined),
                            onPressed: _canWrite ? _sendPhoto : null,
                          ),
                          IconButton(
                            tooltip: AppLocalizations.of(context)!.sendFile,
                            icon: const Icon(Icons.attach_file_rounded),
                            onPressed: _canWrite ? _sendFile : null,
                          ),
                          Expanded(
                            child: TextField(
                              enabled: _canWrite,
                              controller: _controller,
                              minLines: 1,
                              maxLines: kIsWeb ? 4 : 1,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _send(),
                              decoration: InputDecoration(
                                hintText: AppLocalizations.of(context)!
                                    .writeMessageHint,
                                hintStyle: TextStyle(color: muted),
                                filled: kIsWeb ? true : null,
                                fillColor: kIsWeb ? surface : null,
                                enabledBorder: kIsWeb
                                    ? OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(24),
                                        borderSide: BorderSide(
                                            color: AppColors.borderOf(context)))
                                    : null,
                                focusedBorder: kIsWeb
                                    ? OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(24),
                                        borderSide: BorderSide(
                                            color:
                                                AppColors.primaryOf(context)))
                                    : null,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Opacity(
                            // Archive (read-only): the send button must look
                            // disabled, not just be disabled.
                            opacity: _canWrite ? 1 : 0.35,
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: kIsWeb ? const Color(0xff105b49) : null,
                                gradient:
                                    kIsWeb ? null : AppColors.heroGradient,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                tooltip:
                                    AppLocalizations.of(context)!.sendMessage,
                                icon: const Icon(Icons.send_rounded,
                                    color: Colors.white, size: 20),
                                onPressed: _canWrite ? _send : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ))),
    );
  }
}
