import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/demo/demo_store.dart';
import '../../core/demo_listing_copy.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/rate_limiter.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'category_art.dart';
import 'elver_feed.dart';

// A disposed session must not leave the same listing locked on the next one.
final _openApplications = Provider<Set<(String, String)>>((ref) => {});

// Session-only, never written to browser storage. A changed listing starts fresh.
typedef _NoteKey = (String, String, String, String, String, String, bool);
final _applicationNotes = Provider<Map<_NoteKey, String>>((ref) => {});

/// Keep the same confirmation and validation across the feed and detail page.
Future<void> showInterestFlow(
  BuildContext context,
  WidgetRef ref,
  RequestModel request, {
  required String uid,
  required String actorName,
}) async {
  final t = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  final key = (uid, request.id);
  if (request.ownerId == uid ||
      !request.isOpen ||
      request.isExpired ||
      DemoStore.instance.isBlocked(request.ownerId)) {
    messenger.showSnackBar(SnackBar(
        content: Text(request.ownerId == uid
            ? t.ownListingHint
            : DemoStore.instance.isBlocked(request.ownerId)
                ? t.listingLinkBlocked
                : t.statusClosed)));
    return;
  }
  final inFlight = ref.read(_openApplications);
  if (!inFlight.add(key)) return;
  try {
    final listings = ref.read(requestRepositoryProvider);
    final applications = ref.read(applicationRepositoryProvider);
    final notices = ref.read(notificationRepositoryProvider);
    final demo = DemoStore.instance.demoMode;
    final drafts = ref.read(_applicationNotes);
    final noteKey = (
      uid,
      request.id,
      request.ownerId,
      request.title,
      request.description,
      request.kind,
      request.isGroup
    );
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      backgroundColor: feedSurface(context),
      constraints: const BoxConstraints(maxWidth: 540),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => InterestSheet(
        request: request,
        demo: demo,
        initialNote: drafts[noteKey] ?? '',
        onNote: (value) {
          drafts.remove(noteKey);
          if (value.trim().isEmpty) return;
          if (drafts.length >= 20) drafts.remove(drafts.keys.first);
          drafts[noteKey] = value;
        },
        refresh: () => listings.getRequest(request.id),
        send: (intro, waitlist) async {
          final created = await applications.apply(
              requestId: request.id,
              ownerId: request.ownerId,
              applicantId: uid,
              waitlist: waitlist,
              intro: intro);
          drafts.remove(noteKey);
          if (created) {
            // The application is already saved even if the notification fails.
            unawaited(Future<void>.sync(() => notices.notify(
                  recipientId: request.ownerId,
                  type: NotificationType.applicationReceived,
                  actorId: uid,
                  actorName: actorName,
                  listingId: request.id,
                  listingTitle: request.title,
                  applicationId: '${request.id}_$uid',
                  dedupeKey: 'interest_${request.id}_$uid',
                )).catchError((Object _) {}));
          }
          return created;
        },
      ),
    );
    if (result != null && messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(result)));
    }
  } finally {
    inFlight.remove(key);
  }
}

class InterestSheet extends StatefulWidget {
  final RequestModel request;
  final bool demo;
  final String initialNote;
  final ValueChanged<String>? onNote;
  final Future<RequestModel?> Function() refresh;
  final Future<bool> Function(String intro, bool waitlist) send;
  const InterestSheet(
      {super.key,
      required this.request,
      required this.demo,
      this.initialNote = '',
      this.onNote,
      required this.refresh,
      required this.send});

  @override
  State<InterestSheet> createState() => _InterestSheetState();
}

class _InterestSheetState extends State<InterestSheet> {
  late final _note = TextEditingController(text: widget.initialNote);
  final _focus = FocusNode();
  late bool _restored = widget.initialNote.isNotEmpty;

  void _changed(String value) {
    widget.onNote?.call(value);
    if (_restored) setState(() => _restored = false);
  }

  void _insertNote(String value) {
    if (_sending || _note.text.isNotEmpty) return;
    _note.value = TextEditingValue(
        text: value, selection: TextSelection.collapsed(offset: value.length));
    _changed(value);
    _focus.requestFocus();
  }

  late bool _waiting = widget.request.isFull;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _focus.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    final t = AppLocalizations.of(context)!;
    final original = widget.request;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final current = await widget.refresh();
      if (!mounted) return;
      if (current == null ||
          current.id != original.id ||
          current.ownerId != original.ownerId ||
          current.title != original.title ||
          current.description != original.description ||
          current.kind != original.kind ||
          current.isGroup != original.isGroup ||
          current.city != original.city ||
          current.communityId != original.communityId ||
          current.rewardNote != original.rewardNote) {
        _error = t.applyUnavailable;
        return;
      }
      if (!current.isOpen || current.isExpired) {
        _error = t.statusClosed;
        return;
      }
      if (current.isFull != _waiting) {
        _waiting = current.isFull;
        _error = t.applyChanged;
        return;
      }
      if (!await RateLimiter.tryAcquire('applications', kApplicationLimit)) {
        _error = t.rateLimitReached;
        return;
      }
      if (!mounted) return;
      if (DemoStore.instance.isBlocked(current.ownerId)) {
        _error = t.listingLinkBlocked;
        return;
      }
      final created = await widget.send(_note.text.trim(), _waiting);
      if (!mounted) return;
      Navigator.of(context).pop(!created
          ? t.alreadyInterestedSnack
          : _waiting
              ? t.waitlistSnack
              : widget.demo
                  ? t.demoOwnerReplied
                  : t.interestSavedSnack);
    } catch (_) {
      _error = t.interestFailedSnack;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final r = widget.request;
    final ink = feedForeground(context);
    final action = _waiting
        ? t.joinWaitlist
        : r.isGroup
            ? t.joinGroup
            : t.sendInterest;
    return PopScope(
      canPop: !_sending,
      child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                20, 12, 20, 22 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(
                            _waiting
                                ? t.joinWaitlist
                                : r.isGroup
                                    ? t.joinGroup
                                    : r.isOffer
                                        ? t.iAmInterested
                                        : t.iCanHelp,
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 22,
                                color: ink))),
                    IconButton(
                        tooltip: t.commonClose,
                        icon: const Icon(Icons.close_rounded),
                        onPressed:
                            _sending ? null : () => Navigator.pop(context)),
                  ]),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: AppColors.surfaceOf(context),
                        borderRadius: BorderRadius.circular(18)),
                    child: Row(children: [
                      CategoryArt(r.offerCategory, size: 56),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(r.displayTitle(context),
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                    color: ink)),
                            if (r.ownerName.isNotEmpty || r.city.isNotEmpty)
                              Text(
                                  [r.ownerName, r.city]
                                      .where((s) => s.isNotEmpty)
                                      .join(' · '),
                                  style: TextStyle(
                                      color: AppColors.mutedOf(context))),
                          ])),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  Text(
                      widget.demo
                          ? t.applyDemo
                          : _waiting
                              ? t.applyWait
                              : t.applyNext,
                      style: TextStyle(color: ink, height: 1.4)),
                  if (widget.demo && _waiting) Text(t.applyWait),
                  const SizedBox(height: 16),
                  Text(t.introTitle,
                      style:
                          TextStyle(fontWeight: FontWeight.w700, color: ink)),
                  const SizedBox(height: 8),
                  if (_restored)
                    Text(t.noteRestored,
                        style: TextStyle(color: AppColors.primaryOf(context))),
                  TextField(
                    focusNode: _focus,
                    onChanged: _changed,
                    controller: _note,
                    readOnly: _sending,
                    maxLength: 280,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                        hintText: r.isOffer ? t.applyOfferHint : t.introHint,
                        hintMaxLines: 3,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16))),
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _note,
                      builder: (context, value, _) => value.text.isNotEmpty
                          ? const SizedBox.shrink()
                          : Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                  icon: const Icon(Icons.edit_note_rounded),
                                  label: Text(t.noteInsert),
                                  onPressed: _sending
                                      ? null
                                      : () => _insertNote(r.isGroup
                                          ? t.noteEvent
                                          : r.isOffer
                                              ? t.noteOffer
                                              : t.noteAsk)))),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.shield_outlined,
                        size: 18, color: AppColors.primaryOf(context)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(t.applyPrivacy,
                            style: TextStyle(
                                color: AppColors.mutedOf(context),
                                height: 1.35))),
                  ]),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Semantics(
                            liveRegion: true,
                            child: Text(_error!,
                                style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                    fontWeight: FontWeight.w600)))),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          backgroundColor: const Color(0xff105b49),
                          foregroundColor: Colors.white),
                      onPressed: _sending ? null : _submit,
                      icon: _sending
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.send_rounded, size: 18),
                      label: Text(action, textAlign: TextAlign.center)),
                ]),
          )),
    );
  }
}
