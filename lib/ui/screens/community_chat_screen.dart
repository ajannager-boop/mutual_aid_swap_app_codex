import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/chat_format.dart';
import '../../core/connections_logic.dart';
import '../../core/demo/demo_store.dart';
import '../../core/models/community_model.dart';
import '../../core/models/message_model.dart';
import '../../core/providers.dart';
import '../../core/rate_limiter.dart';
import '../../core/repositories/safety_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/chat_bits.dart';
import '../widgets/empty_state.dart';
import '../widgets/live_name.dart';
import '../widgets/error_state.dart';
import '../widgets/translatable_text.dart';
import 'communities_screen.dart';

/// Community chat: one members-only thread per community.
/// Owner/moderator messages can be pinned as announcements (shown
/// in a banner above the thread); photo/file messages, on-device
/// translation, report/block and moderation delete mirror the
/// other chats. Rules enforce membership server-side; a
/// non-member who somehow lands here sees the members-only note
/// instead of a composer.
class CommunityChatScreen extends ConsumerStatefulWidget {
  final CommunityModel community;
  const CommunityChatScreen({super.key, required this.community});

  @override
  ConsumerState<CommunityChatScreen> createState() =>
      _CommunityChatScreenState();
}

class _CommunityChatScreenState extends ConsumerState<CommunityChatScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  late Stream<List<MessageModel>> _messages;
  late Stream<CommunityModel?> _communityStream;
  CommunityModel? _community;
  bool _sending = false;
  DateTime? _readMarkedThrough;

  String get _uid => communityUid();
  String get _myName => communityActorName();
  CommunityModel get _c => _community ?? widget.community;
  bool get _member => _c.isMember(_uid);
  bool get _leader => _c.isLeader(_uid);

  Stream<List<MessageModel>> _watch() => ref
      .read(messageRepositoryProvider)
      .watchCommunityMessages(widget.community.id, limit: kChatHistoryLimit);

  @override
  void initState() {
    super.initState();
    _community = widget.community;
    _messages = _watch();
    _communityStream = ref
        .read(communityRepositoryProvider)
        .watchCommunity(widget.community.id);
    _communityStream.listen((c) {
      if (mounted && c != null) setState(() => _community = c);
    }, onError: (_) {});
    ref
        .read(personalRepositoryProvider)
        .markRead(_uid, communityThreadKey(widget.community.id));
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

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
      ref
          .read(personalRepositoryProvider)
          .markRead(_uid, communityThreadKey(widget.community.id));
    });
  }

  Future<bool> _acquire() async {
    if (await RateLimiter.tryAcquire('messages', kMessageLimit)) return true;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
    }
    return false;
  }

  void _failed() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.errorStateHint)));
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending || !_member) return;
    if (!await _acquire()) return;
    _sending = true;
    _controller.clear();
    try {
      await ref.read(messageRepositoryProvider).sendCommunityMessage(
            communityId: _c.id,
            senderId: _uid,
            senderName: _myName,
            text: text,
          );
      _scrollToEnd();
    } catch (_) {
      if (mounted && _controller.text.isEmpty) _controller.text = text;
      _failed();
    } finally {
      _sending = false;
    }
  }

  void _scrollToEnd() {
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
    if (!_member) return;
    final bytes = await pickChatPhoto(context);
    if (bytes == null || !mounted) return;
    if (!await _acquire()) return;
    try {
      await ref.read(messageRepositoryProvider).sendCommunityPhotoMessage(
            communityId: _c.id,
            senderId: _uid,
            senderName: _myName,
            bytes: bytes,
          );
      _scrollToEnd();
    } catch (_) {
      _failed();
    }
  }

  Future<void> _sendFile() async {
    if (!_member || _sending) return;
    final file = await pickChatFileWithFeedback(context);
    if (file == null || !mounted) return;
    if (!await _acquire()) return;
    _sending = true;
    try {
      await ref.read(messageRepositoryProvider).sendCommunityFileMessage(
            communityId: _c.id,
            senderId: _uid,
            senderName: _myName,
            file: file,
          );
      _scrollToEnd();
    } catch (_) {
      _failed();
    } finally {
      _sending = false;
    }
  }

  Future<void> _blockSender(MessageModel m) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await SafetyRepository().blockUser(
        blockerId: _uid,
        blockedId: m.senderId,
        blockedName: m.senderName,
      );
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.blockedChatNote)));
      }
    } catch (_) {
      _failed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_c.name,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            Text(
              '${l10n.communityChat} · ${l10n.communityMembersCount(_c.memberCount)}',
              style: TextStyle(fontSize: 11, color: muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      body: !_member
          ? Center(
              child: EmptyState(
                icon: Icons.lock_outline_rounded,
                title: l10n.communityChat,
                hint: l10n.chatMembersOnly,
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: StreamBuilder<List<MessageModel>>(
                    stream: _messages,
                    builder: (context, snap) {
                      final list = (snap.data ?? const <MessageModel>[])
                          .where((m) =>
                              m.senderId == _uid ||
                              !DemoStore.instance.isBlocked(m.senderId))
                          .toList();
                      _markSeen(list);
                      if (snap.hasError && list.isEmpty) {
                        return ErrorState(
                            onRetry: () =>
                                setState(() => _messages = _watch()));
                      }
                      final pinned =
                          list.where((m) => m.pinned).toList();
                      if (list.isEmpty) {
                        return Center(
                          child: EmptyState(
                            icon: Icons.forum_outlined,
                            title: l10n.noMessagesYet,
                            hint: l10n.communityChatHint,
                          ),
                        );
                      }
                      final separators = chatSeparators(
                          list.map((m) => m.createdAt).toList(),
                          DateTime.now());
                      return Column(
                        children: [
                          if (pinned.isNotEmpty)
                            _pinnedBanner(context, pinned.last),
                          Expanded(
                            child: ListView.builder(
                              controller: _scrollController,
                              padding: const EdgeInsets.all(16),
                              itemCount: list.length,
                              itemBuilder: (ctx, i) {
                                final m = list[i];
                                final mine = m.senderId == _uid;
                                final separator = separators[i];
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (separator != null)
                                      ChatSeparatorLabel(
                                          separator: separator),
                                    Align(
                                      alignment: mine
                                          ? Alignment.centerRight
                                          : Alignment.centerLeft,
                                      child: Semantics(
                                        hint: l10n.messageActionsHint,
                                        child: GestureDetector(
                                          onLongPress: () =>
                                              showMessageActions(
                                            context,
                                            message: m,
                                            listingId: _c.id,
                                            reporterId: _uid,
                                            scope: 'community',
                                            scopeId: _c.id,
                                            canPin: _leader,
                                            canDelete:
                                                mine || _leader,
                                            onTogglePin: () => ref
                                                .read(
                                                    messageRepositoryProvider)
                                                .setCommunityMessagePinned(
                                                    _c.id, m.id, !m.pinned),
                                            onDeleteMessage: () => ref
                                                .read(
                                                    messageRepositoryProvider)
                                                .deleteCommunityMessage(
                                                    _c.id, m.id),
                                            onBlockSender: () =>
                                                _blockSender(m),
                                          ),
                                          child: Container(
                                            margin: const EdgeInsets.only(
                                                bottom: 10),
                                            padding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 14,
                                                    vertical: 10),
                                            constraints: BoxConstraints(
                                                maxWidth: MediaQuery.of(context)
                                                        .size
                                                        .width *
                                                    0.78),
                                            decoration: BoxDecoration(
                                              color: mine
                                                  ? AppColors.primary
                                                  : surface,
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              border: m.pinned
                                                  ? Border.all(
                                                      color: AppColors.primary
                                                          .withOpacity(0.5))
                                                  : null,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                if (m.pinned)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            bottom: 3),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                            Icons
                                                                .push_pin_rounded,
                                                            size: 12,
                                                            color: mine
                                                                ? Colors.white70
                                                                : AppColors
                                                                    .primaryOf(
                                                                        context)),
                                                        const SizedBox(width: 4),
                                                        Text(
                                                          l10n.pinnedAnnouncement,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: mine
                                                                ? Colors.white70
                                                                : AppColors
                                                                    .primaryOf(
                                                                        context),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                if (!mine)
                                                  LiveName(
                                                    uid: m.senderId,
                                                    fallback: m.senderName,
                                                    builder: (senderName) =>
                                                        senderName.isEmpty
                                                            ? const SizedBox
                                                                .shrink()
                                                            : Padding(
                                                                padding:
                                                                    const EdgeInsets
                                                                        .only(
                                                                        bottom:
                                                                            3),
                                                                child: Text(
                                                                    senderName,
                                                                    style: TextStyle(
                                                                        fontSize:
                                                                            11,
                                                                        fontWeight:
                                                                            FontWeight
                                                                                .w800,
                                                                        color: AppColors.primaryOf(
                                                                            context))),
                                                              ),
                                                  ),
                                                if (m.isPhoto)
                                                  ChatPhotoBubble(
                                                      messageId: m.id)
                                                else if (m.isFile)
                                                  ChatFileBubble(
                                                      message: m, mine: mine)
                                                else if (mine ||
                                                    !DemoStore.instance
                                                        .translateMessages)
                                                  LinkifiedText(
                                                    text: m.text,
                                                    style: TextStyle(
                                                        color: mine
                                                            ? Colors.white
                                                            : text,
                                                        fontSize: 14,
                                                        height: 1.4),
                                                    linkColor: mine
                                                        ? Colors.white
                                                        : AppColors.primaryOf(
                                                            context),
                                                  )
                                                else
                                                  TranslatableText(
                                                    original: m.text,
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
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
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
                          onPressed: _sendPhoto,
                        ),
                        IconButton(
                          tooltip: l10n.sendFile,
                          icon: const Icon(Icons.attach_file_rounded),
                          onPressed: _sendFile,
                        ),
                        Expanded(
                          child: TextField(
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
                            onPressed: _send,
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

  Widget _pinnedBanner(BuildContext context, MessageModel m) {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.primary
            .withOpacity(AppColors.isDark(context) ? 0.18 : 0.09),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.primary.withOpacity(0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.campaign_rounded,
              size: 19, color: AppColors.primaryOf(context)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.pinnedAnnouncement,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryOf(context))),
                const SizedBox(height: 2),
                if (m.isPhoto || m.isFile)
                  Text(m.isPhoto ? l10n.chatPhotoLabel : m.fileName,
                      style: TextStyle(
                          fontSize: 13, color: AppColors.textOf(context)))
                else
                  TranslatableText(
                    original: m.text,
                    style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: AppColors.textOf(context)),
                    mutedColor: muted,
                  ),
                LiveName(
                  uid: m.senderId,
                  fallback: m.senderName,
                  builder: (senderName) => senderName.isEmpty
                      ? const SizedBox.shrink()
                      : Text(senderName,
                          style: TextStyle(fontSize: 11.5, color: muted)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
