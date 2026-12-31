import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/demo/demo_store.dart';
import '../../core/demo_listing_copy.dart';
import '../../core/event_time.dart';
import '../../core/invite.dart';
import '../../core/weekly_digest.dart';
import '../widgets/feed_interests.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_art.dart';
import '../widgets/category_style.dart';
import '../widgets/elver_feed.dart';
import '../widgets/section_page.dart';
import '../widgets/error_state.dart';
import 'invite_screen.dart';
import 'request_detail_screen.dart';
import 'new_listing.dart';

class WeeklyScreen extends ConsumerStatefulWidget {
  final String city, country, uid;
  final Set<String> initialTopics;
  final ValueChanged<Set<String>>? onTopics;
  final bool personal;
  const WeeklyScreen(
      {super.key,
      this.initialTopics = const {},
      this.onTopics,
      this.personal = false,
      required this.city,
      required this.country,
      required this.uid});
  @override
  ConsumerState<WeeklyScreen> createState() => _WeeklyState();
}

class _WeeklyState extends ConsumerState<WeeklyScreen> {
  late int filter = widget.personal ? 3 : 0;
  late Set<String> topics = widget.initialTopics;
  bool busy = false;
  final saving = <String>{};
  Set<String> seen = {};
  late final repo = ref.read(requestRepositoryProvider);
  late Stream<List<RequestModel>> posts = repo.watchRequests();
  late final favorites =
      ref.read(personalRepositoryProvider).watchFavorites(widget.uid);
  String get key => weeklySeenKey(widget.uid, widget.country, widget.city);

  Future<void> _editTopics() async {
    final chosen = await showDialog<Set<String>>(
        context: context,
        builder: (_) => FeedInterests(initial: topics, weekly: true));
    if (chosen == null || !mounted) return;
    setState(() => topics = chosen);
    widget.onTopics?.call(chosen);
  }

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() => seen = {...?prefs.getStringList(key), ...seen});
      }
    } catch (_) {
      _error();
    }
  }

  void _error() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.actionFailedRetry)));
    }
  }

  Future<void> _mark(List<RequestModel> visible) async {
    setState(() => busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final ids = {
        ...visible.map((r) => r.id),
        ...seen,
        ...?prefs.getStringList(key)
      }.take(500).toList();
      if (await prefs.setStringList(key, ids)) {
        if (mounted) setState(() => seen = ids.toSet());
      } else {
        _error();
      }
    } catch (_) {
      _error();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save(String id, bool value) async {
    setState(() => saving.add(id));
    try {
      await ref
          .read(personalRepositoryProvider)
          .setFavorite(widget.uid, id, value);
    } catch (_) {
      _error();
    } finally {
      if (mounted) setState(() => saving.remove(id));
    }
  }

  Future<void> _more() async {
    setState(() => busy = true);
    try {
      await repo.loadMoreRequests();
    } catch (_) {
      _error();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final city = widget.city.trim();
    final pilot = city.toLowerCase() == 'eindhoven' && widget.country == 'NL';
    return Scaffold(
        backgroundColor: feedSurface(context),
        appBar: sectionBar(context, t.weekTitle, actions: [
          IconButton(
              tooltip: t.inviteFriends,
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => InviteScreen(
                          initial:
                              pilot ? InviteVisit.week : InviteVisit.general))),
              icon: const Icon(Icons.ios_share_rounded))
        ]),
        body: StreamBuilder<List<RequestModel>>(
            stream: posts,
            builder: (ctx, snap) {
              if (snap.hasError) {
                return ErrorState(onRetry: () {
                  repo.refreshRequests();
                  setState(() => posts = repo.watchRequests());
                });
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final digest = WeeklyDigest(
                  posts: snap.data!,
                  uid: widget.uid,
                  city: city,
                  country: widget.country,
                  now: DateTime.now(),
                  interests: topics,
                  seen: seen,
                  blocked: DemoStore.instance.isBlocked);
              final events = digest.events;
              final recent = digest.recent;
              return StreamBuilder<Set<String>>(
                  stream: favorites,
                  builder: (ctx, fav) {
                    final saved = fav.data ?? const <String>{};
                    final rows = filter == 3
                        ? digest.matches
                        : filter == 0
                            ? events
                            : filter == 1
                                ? recent
                                : [...events, ...recent]
                                    .where((r) => saved.contains(r.id))
                                    .toList();
                    final unread =
                        rows.where((r) => !seen.contains(r.id)).length;
                    return ListView(padding: sectionInsets(context), children: [
                      SectionIntro(
                          city.isEmpty ? t.weekTitle : city,
                          filter == 3
                              ? (topics.isEmpty
                                  ? t.weekChoose
                                  : unread > 0
                                      ? t.weekMatches(unread)
                                      : rows.isEmpty
                                          ? t.weekQuiet
                                          : t.weekAllSeen)
                              : t.weekIntro,
                          'social'),
                      const SizedBox(height: 12),
                      SectionFilters([
                        '${t.eventsTitle} (${events.length})',
                        '${t.weekRecent} (${recent.length})',
                        t.weekSaved,
                        if (city.isNotEmpty) t.weekPersonal
                      ], filter, (i) => setState(() => filter = i)),
                      if (filter == 3) ...[
                        const SizedBox(height: 8),
                        Material(
                            color: AppColors.softOf(context),
                            borderRadius: BorderRadius.circular(16),
                            child: ListTile(
                                onTap: _editTopics,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16)),
                                leading: Icon(Icons.tune_rounded,
                                    color: AppColors.primaryOf(context)),
                                title: Text(t.feedInterests,
                                    style: TextStyle(
                                        color: feedForeground(context),
                                        fontWeight: FontWeight.w800)),
                                subtitle: topics.isEmpty
                                    ? null
                                    : Text(
                                        topics
                                            .map((v) =>
                                                localizedCategory(context, v))
                                            .join(' · '),
                                        style: TextStyle(
                                            color: AppColors.mutedOf(context))),
                                trailing:
                                    const Icon(Icons.chevron_right_rounded))),
                        const SizedBox(height: 10),
                      ],
                      if (fav.hasError) Text(t.actionFailedRetry),
                      if (rows.isNotEmpty &&
                          filter != 2 &&
                          (filter != 3 || unread > 0))
                        Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                                onPressed: busy || unread == 0
                                    ? null
                                    : () => _mark(rows),
                                icon: const Icon(Icons.done_all_rounded,
                                    size: 18),
                                label: Text(unread == 0
                                    ? t.weekAllSeen
                                    : '${t.weekMark} ($unread)'))),
                      if (filter == 2)
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Text(t.weekSaveHint))
                      else if (rows.isEmpty && filter != 3)
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child:
                                Text(filter == 0 ? t.eventEmpty : t.weekEmpty)),
                      for (final r in rows)
                        _item(r, t, saved.contains(r.id),
                            fav.hasData && !fav.hasError),
                      if (repo.hasMoreRequests)
                        OutlinedButton(
                            onPressed: busy ? null : _more,
                            child: Text(t.arrivalMore)),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                          onPressed: () =>
                              showNewListing(context, event: filter == 0),
                          icon: const Icon(Icons.add_rounded),
                          label:
                              Text(filter == 0 ? t.eventCreate : t.addRequest)),
                      const SizedBox(height: 20)
                    ]);
                  });
            }));
  }

  Widget _item(RequestModel r, AppLocalizations t, bool saved, bool ready) {
    final date = r.isGroup ? eventStart(r.description) : null;
    return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
            color: AppColors.surfaceOf(context),
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
                onTap: () async {
                  if (!seen.contains(r.id)) _mark([r]);
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => RequestDetailScreen(request: r)));
                },
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 14, 4, 14),
                    child: Row(children: [
                      CategoryArt(
                          r.subcategory == 'cycling_tour'
                              ? 'vehicle'
                              : r.offerCategory,
                          size: 52),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(
                                [
                                  if (!seen.contains(r.id)) t.weekFresh,
                                  if (date != null)
                                    DateFormat.MMMEd(t.localeName)
                                        .add_Hm()
                                        .format(date)
                                  else
                                    localizedCategory(context, r.offerCategory)
                                ].join(' · '),
                                style: TextStyle(
                                    color: AppColors.primaryOf(context),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800)),
                            const SizedBox(height: 4),
                            Text(r.displayTitle(context),
                                style: TextStyle(
                                    color: feedForeground(context),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    height: 1.2)),
                            const SizedBox(height: 4),
                            Text(
                                r.isGroup
                                    ? r.isFull
                                        ? t.groupFull
                                        : r.isUnlimited
                                            ? t.capacityUnlimited
                                            : '${t.eventFree} · ${r.capacity - r.acceptedCount}'
                                    : r.isOffer
                                        ? t.filterOffers
                                        : t.filterRequests,
                                style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.mutedOf(context)))
                          ])),
                      IconButton(
                          tooltip: saved ? t.favoriteRemove : t.favoriteAdd,
                          onPressed: !ready || saving.contains(r.id)
                              ? null
                              : () => _save(r.id, !saved),
                          icon: Icon(
                              saved
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color:
                                  saved ? feedOrange : feedForeground(context)))
                    ])))));
  }
}
