import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/demo/demo_store.dart';
import '../../core/demo_listing_copy.dart';
import '../../core/event_time.dart';
import '../../core/models/application_model.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/status.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_art.dart';
import '../widgets/elver_feed.dart';
import '../widgets/error_state.dart';
import '../widgets/section_page.dart';
import 'request_detail_screen.dart';
import 'request_form.dart';

class EventsScreen extends ConsumerStatefulWidget {
  final String uid, city;
  const EventsScreen({super.key, required this.uid, required this.city});
  @override
  ConsumerState<EventsScreen> createState() => _EventsState();
}

class _EventsState extends ConsumerState<EventsScreen> {
  int filter = 0;
  bool busy = false;
  late final repo = ref.read(requestRepositoryProvider);
  late Stream<List<RequestModel>> requests = repo.watchRequests();
  late Stream<List<ApplicationModel>> apps =
      ref.read(applicationRepositoryProvider).watchApplications(widget.uid);
  Future<void> more() async {
    setState(() => busy = true);
    try {
      await repo.loadMoreRequests();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context)!.errorStateTitle)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return Scaffold(
        backgroundColor: feedSurface(context),
        appBar: sectionBar(context, t.eventsTitle),
        bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
                padding: sectionInsets(context, bottom: 12),
                child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff105b49),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(t.eventCreate),
                    onPressed: () => showDialog<bool>(
                        context: context,
                        builder: (_) => const RequestFormDialog(
                            event: true,
                            guided: true,
                            startWithOffer: true))))),
        body: StreamBuilder<List<RequestModel>>(
            stream: requests,
            builder: (context, snap) {
              if (snap.hasError) {
                return ErrorState(onRetry: () {
                  repo.refreshRequests();
                  setState(() => requests = repo.watchRequests());
                });
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              return StreamBuilder<List<ApplicationModel>>(
                  stream: apps,
                  builder: (context, s) {
                    if (s.hasError) {
                      return ErrorState(
                          onRetry: () => setState(() => apps = ref
                              .read(applicationRepositoryProvider)
                              .watchApplications(widget.uid)));
                    }
                    final statuses = {
                      for (final a in s.data ?? const <ApplicationModel>[])
                        if (a.applicantId == widget.uid) a.requestId: a.status
                    };
                    final events = <RequestModel>[];
                    final now = DateTime.now();
                    for (final r in snap.data!) {
                      if (!r.isGroup ||
                          !r.isOpen ||
                          r.isExpired ||
                          DemoStore.instance.isBlocked(r.ownerId)) {
                        continue;
                      }
                      final start = eventStart(r.description);
                      if (start != null && start.isBefore(now)) {
                        continue;
                      }
                      if (filter == 1 && r.isFull) continue;
                      if (filter == 2 &&
                          r.ownerId != widget.uid &&
                          !r.participants.contains(widget.uid)) {
                        continue;
                      }
                      if (filter != 2 &&
                          widget.city.isNotEmpty &&
                          r.city.trim().toLowerCase() !=
                              widget.city.trim().toLowerCase()) {
                        continue;
                      }
                      events.add(r);
                    }
                    events.sort((a, b) {
                      final x = eventStart(a.description),
                          y = eventStart(b.description);
                      if (x == null && y == null) {
                        return b.createdAt.compareTo(a.createdAt);
                      }
                      if (x == null) return 1;
                      return y == null ? -1 : x.compareTo(y);
                    });
                    return ListView(
                        padding: sectionInsets(context, bottom: 12),
                        children: [
                          SectionIntro(
                              t.eventsWelcome, t.eventsIntro, 'social'),
                          const SizedBox(height: 12),
                          SectionFilters([
                            widget.city.isEmpty ? t.categoryAll : widget.city,
                            t.eventsAvailable,
                            t.eventsMine
                          ], filter, (i) => setState(() => filter = i)),
                          const SizedBox(height: 12),
                          if (events.isEmpty)
                            Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(t.eventEmpty,
                                    textAlign: TextAlign.center)),
                          for (final r in events)
                            _card(context, r, statuses[r.id]),
                          if (repo.hasMoreRequests)
                            OutlinedButton(
                                onPressed: busy ? null : more,
                                child: Text(t.arrivalMore)),
                        ]);
                  });
            }));
  }

  Widget _card(BuildContext context, RequestModel r, String? status) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    final start = eventStart(r.description);
    final when = start == null
        ? t.eventUndated
        : '${MaterialLocalizations.of(context).formatMediumDate(start)} · ${TimeOfDay.fromDateTime(start).format(context)}';
    final role = r.ownerId == widget.uid
        ? t.organizer
        : r.participants.contains(widget.uid)
            ? t.eventGoing
            : switch (status) {
                ApplicationStatus.pending => t.statusPending,
                ApplicationStatus.waitlisted => t.waitlisted,
                ApplicationStatus.chatting => t.statusChatting,
                ApplicationStatus.rejected => t.statusRejected,
                ApplicationStatus.notSelected => t.statusNotSelected,
                _ => '',
              };
    return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Material(
            color: AppColors.surfaceOf(context),
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => RequestDetailScreen(request: r))),
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            CategoryArt(
                                r.subcategory == 'cycling_tour'
                                    ? 'vehicle'
                                    : r.offerCategory,
                                size: 60),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(when,
                                      style: TextStyle(
                                          color: AppColors.primaryOf(context),
                                          fontWeight: FontWeight.w800)),
                                  Text(r.displayTitle(context),
                                      style: TextStyle(
                                          color: ink,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 19,
                                          height: 1.2)),
                                ])),
                            Icon(Icons.chevron_right_rounded, color: ink),
                          ]),
                          const SizedBox(height: 10),
                          Text(
                              eventBody(
                                  r.sampleCopy(context)?.body ?? r.description),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: ink, height: 1.4)),
                          const SizedBox(height: 12),
                          Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(r.locationLabel,
                                    style: TextStyle(
                                        color: AppColors.mutedOf(context))),
                                Text(
                                    r.isUnlimited
                                        ? t.unlimitedBadge
                                        : r.isFull
                                            ? t.groupFull
                                            : '${t.eventFree} · ${r.capacity - r.acceptedCount}',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: ink)),
                                if (role.isNotEmpty)
                                  Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                          color: const Color(0xffffe7cd),
                                          borderRadius:
                                              BorderRadius.circular(16)),
                                      child: Text(role,
                                          style: const TextStyle(
                                              color: feedInk,
                                              fontWeight: FontWeight.w700))),
                              ]),
                        ])))));
  }
}
