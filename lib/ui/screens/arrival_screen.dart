import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/arrival_recommendations.dart';
import '../../core/local_groups.dart';
import '../../core/saved_search.dart';
import '../../core/repositories/personal_repository.dart';
import '../widgets/neighbourhood_feed.dart';
import 'community_detail_screen.dart';
import '../../core/listing_templates.dart';
import '../../core/models/user_model.dart';
import '../../core/demo/demo_store.dart';
import '../../core/demo_listing_copy.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_art.dart';
import '../widgets/elver_feed.dart';
import '../widgets/error_state.dart';
import '../widgets/section_page.dart';
import 'communities_screen.dart';
import '../../core/invite.dart';
import 'invite_screen.dart';
import 'request_detail_screen.dart';
import 'new_listing.dart';

extension ArrivalPresentation on LocalTopic {
  String get art => switch (this) {
        LocalTopic.language => 'education',
        LocalTopic.home => 'home_repair',
        LocalTopic.bike => 'vehicle',
        LocalTopic.social => 'social',
      };
  String label(AppLocalizations t) => switch (this) {
        LocalTopic.language => t.arrivalLanguage,
        LocalTopic.home => t.arrivalHome,
        LocalTopic.bike => t.arrivalBike,
        LocalTopic.social => t.arrivalSocial,
      };

  List<ListingTemplate> get ideas {
    final ids = switch (this) {
      LocalTopic.language => ['dutch_practice', 'language_practice'],
      LocalTopic.home => ['moving_help', 'ladder_borrow'],
      LocalTopic.bike => ['cycle_ask', 'bike_repair'],
      LocalTopic.social => ['coffee_meet', 'walking_group'],
    };
    return [
      for (final id in ids) kListingTemplates.firstWhere((t) => t.id == id)
    ];
  }
}

class ArrivalEntry extends StatelessWidget {
  final String city, country;
  const ArrivalEntry({super.key, required this.city, required this.country});
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Material(
            color: const Color(0xff104f40),
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        ArrivalScreen(city: city, country: country))),
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      const CategoryArt('social', size: 60),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(city,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: Color(0xffffbd85),
                                    fontWeight: FontWeight.w700)),
                            Text(t.arrivalWelcome,
                                style: const TextStyle(
                                    fontSize: 19,
                                    height: 1.2,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white)),
                          ])),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward_rounded,
                          color: Colors.white)
                    ])))));
  }
}

class ArrivalScreen extends ConsumerStatefulWidget {
  final String city, country;
  final LocalTopic? initialTopic;
  const ArrivalScreen(
      {super.key,
      this.initialTopic,
      required this.city,
      required this.country});
  @override
  ConsumerState<ArrivalScreen> createState() => _ArrivalState();
}

class _ArrivalState extends ConsumerState<ArrivalScreen> {
  late final uid =
      DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();
  late UserModel viewer = UserModel(uid: uid, name: '');
  Set<String> interests = {};
  bool _picked = false;
  String get _topicKey =>
      'arrival_topic_v1_${uid}_${widget.country}_${widget.city.trim().toLowerCase()}';
  @override
  void initState() {
    super.initState();
    _preferences();
  }

  Future<void> _preferences() async {
    final store = DemoStore.instance;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList('elver_feed_v1_$uid');
      if (!mounted) return;
      final previous = prefs.getString(_topicKey);
      setState(() {
        if (saved != null) interests = saved.skip(1).toSet();
        if (!_picked && widget.initialTopic == null && uid.isNotEmpty) {
          selected =
              LocalTopic.values.where((v) => v.name == previous).firstOrNull ??
                  selected;
        }
      });
    } catch (_) {/* Local preferences are optional. */}
    if (!mounted || uid.isEmpty) return;
    try {
      final profile = store.demoMode
          ? store.demoUser()
          : await ref.read(userRepositoryProvider).getUser(uid);
      if (mounted && profile != null) setState(() => viewer = profile);
    } catch (_) {/* Keep city and topic suggestions when offline. */}
  }

  String _reason(ArrivalReason reason, AppLocalizations t) => switch (reason) {
        ArrivalReason.skill => t.matchesYourSkills,
        ArrivalReason.need => t.matchesYourRequest,
        ArrivalReason.area => t.arrivalArea,
        ArrivalReason.interest => t.feedTopicMatch,
        ArrivalReason.language => t.arrivalLanguageMatch,
        ArrivalReason.recent => t.arrivalRecent,
      };
  Widget _ideas(AppLocalizations t) => Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
          color: const Color(0xffffefda),
          borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.lightbulb_outline_rounded, color: Color(0xff9f4308)),
          const SizedBox(width: 8),
          Expanded(
              child: Text(t.arrivalIdeas,
                  style: const TextStyle(
                      color: feedInk,
                      fontSize: 19,
                      fontWeight: FontWeight.w900)))
        ]),
        const SizedBox(height: 6),
        Text(t.arrivalIdeasHint,
            style: const TextStyle(color: feedInk, height: 1.35)),
        for (final idea in selected.ideas)
          Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Material(
                  borderRadius: BorderRadius.circular(15),
                  color: Colors.white,
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                      key: ValueKey('idea-${idea.id}'),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      leading: CategoryArt(idea.category, size: 40),
                      title: Text(idea.title(t),
                          style: const TextStyle(
                              color: feedInk,
                              fontSize: 15,
                              fontWeight: FontWeight.w800)),
                      subtitle: Text(
                          idea.groupActivity
                              ? t.eventsTitle
                              : idea.kind == 'offer'
                                  ? t.badgeOffer
                                  : t.feedRequest,
                          style: const TextStyle(
                              color: Color(0xff406355), fontSize: 12)),
                      trailing: const Icon(Icons.edit_outlined,
                          color: feedInk, size: 20),
                      onTap: () => showNewListing(context,
                          idea: idea,
                          initialSkill: idea.subcategory,
                          startWithOffer: idea.kind == 'offer',
                          guided: true)))),
      ]));
  late LocalTopic selected = widget.initialTopic ?? LocalTopic.language;
  final _scroll = ScrollController();
  int limit = 3;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _select(LocalTopic topic) async {
    setState(() {
      _picked = true;
      selected = topic;
      limit = 3;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (uid.isEmpty) return;
    final key = _topicKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (selected == topic) await prefs.setString(key, topic.name);
    } catch (_) {/* A local preference should not interrupt discovery. */}
  }

  late final personal = ref.read(personalRepositoryProvider);
  late Stream<List<SavedSearch>> searches = personal.watchSavedSearches(uid);
  bool saving = false;

  Future<void> _toggle(
      SavedSearch? active, SavedSearch target, int count) async {
    if (saving) return;
    final t = AppLocalizations.of(context)!;
    setState(() => saving = true);
    try {
      if (active != null) {
        await personal.deleteSavedSearch(uid, active.id);
      } else if (count >= PersonalRepository.savedSearchLimit) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t.searchLimit)));
      } else {
        final now = DateTime.now().toUtc();
        await personal.saveSavedSearch(
            uid,
            SavedSearch(
                id: 'ss${now.microsecondsSinceEpoch}',
                city: target.city,
                country: target.country,
                topic: target.topic,
                createdAt: now,
                lastCheckedAt: now));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t.actionFailedRetry)));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _follow(AppLocalizations t, bool empty) {
    final ink = feedForeground(context);
    return StreamBuilder<List<SavedSearch>>(
        stream: searches,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton.icon(
                onPressed: () =>
                    setState(() => searches = personal.watchSavedSearches(uid)),
                icon: const Icon(Icons.refresh),
                label: Text(t.actionFailedRetry));
          }
          final list = snapshot.data;
          if (list == null) return const LinearProgressIndicator();
          final now = DateTime.now();
          final target = SavedSearch(
              id: '',
              city: widget.city.trim(),
              country: widget.country.trim().toUpperCase(),
              topic: selected.name,
              createdAt: now,
              lastCheckedAt: now);
          final active = list.where(target.sameCriteria).firstOrNull;
          final following = active != null;
          return Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: AppColors.surfaceOf(context),
                  border: Border.all(color: AppColors.borderOf(context)),
                  borderRadius: BorderRadius.circular(20)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      CircleAvatar(
                          radius: 20,
                          backgroundColor: following
                              ? const Color(0xffdbefe5)
                              : const Color(0xffffe6ce),
                          child: Icon(
                              following
                                  ? Icons.bookmark_added_rounded
                                  : Icons.bookmark_add_outlined,
                              color: feedInk)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(
                              [selected.label(t), widget.city].join(' · '),
                              style: TextStyle(
                                  color: ink,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 17))),
                    ]),
                    const SizedBox(height: 10),
                    if (empty)
                      Text(t.arrivalNone,
                          style: TextStyle(
                              color: ink, fontWeight: FontWeight.w600)),
                    Text(t.arrivalFollowHint,
                        style: TextStyle(color: ink, height: 1.4)),
                    const SizedBox(height: 12),
                    if (saving)
                      const LinearProgressIndicator()
                    else if (following)
                      Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Semantics(
                                liveRegion: true,
                                child: Text(t.arrivalFollowing,
                                    style: TextStyle(
                                        color: AppColors.primaryOf(context),
                                        fontWeight: FontWeight.w700))),
                            TextButton(
                                onPressed: () =>
                                    _toggle(active, target, list.length),
                                child: Text(t.arrivalUnfollow))
                          ])
                    else
                      FilledButton(
                          onPressed: () => _toggle(null, target, list.length),
                          child: Text(t.arrivalFollow)),
                  ]));
        });
  }

  bool busy = false;
  late final repo = ref.read(requestRepositoryProvider);
  late Stream<List<RequestModel>> stream = repo.watchRequests();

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
    final ink = feedForeground(context);
    final communities = ref.watch(discoveryGroupsProvider).asData?.value.rows;
    return Scaffold(
        backgroundColor: feedSurface(context),
        appBar: sectionBar(context, widget.city, actions: [
          IconButton(
              tooltip: t.inviteFriends,
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => InviteScreen(
                      initial: widget.city.toLowerCase() == 'eindhoven' &&
                              widget.country == 'NL'
                          ? InviteVisit.eindhoven
                          : InviteVisit.general))))
        ]),
        body: StreamBuilder<List<RequestModel>>(
            stream: stream,
            builder: (context, snap) {
              if (snap.hasError) {
                return ErrorState(onRetry: () {
                  repo.refreshRequests();
                  setState(() => stream = repo.watchRequests());
                });
              }
              final store = DemoStore.instance;
              final guide = ArrivalRecommendations(
                  viewer: viewer,
                  interests: interests,
                  now: DateTime.now(),
                  city: widget.city,
                  country: widget.country,
                  source: snap.data ?? const <RequestModel>[],
                  blocked: store.isBlocked);
              final local = guide.matches;
              final matches = guide.forTopic(selected.matches);
              final nearby = communities == null
                  ? null
                  : suggestLocalGroup(
                      groups: communities,
                      city: widget.city,
                      uid: uid,
                      topic: selected,
                      matchingGroupIds: matches
                          .map((r) => r.communityId)
                          .where((id) => id.isNotEmpty)
                          .toSet(),
                      blocked: store.isBlocked);
              return ListView(
                  controller: _scroll,
                  padding: sectionInsets(context),
                  children: [
                    Text(t.arrivalWeek,
                        style: TextStyle(
                            color: ink,
                            fontSize: 28,
                            height: 1.1,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -.8)),
                    const SizedBox(height: 18),
                    LayoutBuilder(builder: (context, c) {
                      final scale =
                          MediaQuery.textScalerOf(context).scale(16) / 16;
                      final columns = c.maxWidth >= 620 * scale
                          ? 4
                          : c.maxWidth >= 270 * scale.clamp(1, 1.35)
                              ? 2
                              : 1;
                      return Wrap(spacing: 10, runSpacing: 10, children: [
                        for (final topic in LocalTopic.values)
                          SizedBox(
                              width:
                                  (c.maxWidth - (columns - 1) * 10) / columns,
                              child: Semantics(
                                  selected: selected == topic,
                                  button: true,
                                  child: Material(
                                      clipBehavior: Clip.antiAlias,
                                      borderRadius: BorderRadius.circular(18),
                                      color: selected == topic
                                          ? const Color(0xff105b49)
                                          : AppColors.surfaceOf(context),
                                      child: InkWell(
                                          onTap: () => _select(topic),
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 12,
                                                      horizontal: 6),
                                              child: Column(children: [
                                                CategoryArt(topic.art,
                                                    size: 54),
                                                const SizedBox(height: 8),
                                                Text(topic.label(t),
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: selected == topic
                                                            ? Colors.white
                                                            : ink)),
                                                const SizedBox(height: 3),
                                                Text(
                                                    t.mapListingsCount(local
                                                        .where(topic.matches)
                                                        .length),
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                        fontSize: 12,
                                                        color: selected == topic
                                                            ? Colors.white
                                                            : AppColors.mutedOf(
                                                                context))),
                                              ])))))),
                      ]);
                    }),
                    const SizedBox(height: 18),
                    if (snap.hasData && !repo.feedConfirmed)
                      Semantics(
                          liveRegion: true,
                          child: Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(t.feedUnconfirmed,
                                  style: TextStyle(color: ink)))),
                    if (snap.hasData && matches.isNotEmpty)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                              store.demoMode
                                  ? t.arrivalExamples
                                  : t.arrivalReal,
                              style: TextStyle(
                                  color: ink,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800))),
                    if (!snap.hasData)
                      const LinearProgressIndicator()
                    else if (matches.isEmpty && uid.isNotEmpty)
                      _follow(t, repo.feedConfirmed)
                    else if (matches.isEmpty)
                      Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(t.arrivalNone,
                              style: TextStyle(color: ink, height: 1.5)))
                    else
                      for (final r in matches.take(limit))
                        Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Material(
                                color: AppColors.surfaceOf(context),
                                clipBehavior: Clip.antiAlias,
                                borderRadius: BorderRadius.circular(18),
                                child: InkWell(
                                    onTap: () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                            builder: (_) => RequestDetailScreen(
                                                request: r))),
                                    child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(children: [
                                                Icon(
                                                    r.isOffer
                                                        ? Icons
                                                            .volunteer_activism_outlined
                                                        : Icons
                                                            .front_hand_outlined,
                                                    size: 18,
                                                    color: AppColors.primaryOf(
                                                        context)),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                    child: Text(
                                                        r.isOffer
                                                            ? t.badgeOffer
                                                            : t.feedRequest,
                                                        style: TextStyle(
                                                            color: AppColors
                                                                .primaryOf(
                                                                    context),
                                                            fontWeight:
                                                                FontWeight
                                                                    .w700))),
                                                Icon(
                                                    Icons.arrow_forward_rounded,
                                                    color: ink,
                                                    size: 20),
                                              ]),
                                              const SizedBox(height: 6),
                                              Text(r.displayTitle(context),
                                                  style: TextStyle(
                                                      color: ink,
                                                      fontSize: 19,
                                                      fontWeight:
                                                          FontWeight.w800)),
                                              if (guide.ranks[r.id]?.reason
                                                  case final reason?)
                                                Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            top: 4),
                                                    child: Text(
                                                        _reason(reason, t),
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: AppColors
                                                                .primaryOf(
                                                                    context)))),
                                              const SizedBox(height: 4),
                                              Text(
                                                  r.sampleCopy(context)?.body ??
                                                      r.description,
                                                  maxLines: 3,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      color: ink, height: 1.4)),
                                            ]))))),
                    if (snap.hasData && matches.isNotEmpty && uid.isNotEmpty)
                      _follow(t, false),
                    if (matches.length > limit)
                      TextButton(
                          onPressed: () => setState(() => limit += 3),
                          child: Text(t.feedShowMore(
                              (matches.length - limit).clamp(1, 3).toInt()))),
                    if (snap.hasData &&
                        matches.isEmpty &&
                        LocalTopic.values
                            .any((topic) => local.any(topic.matches))) ...[
                      Text(t.arrivalOther,
                          style: TextStyle(
                              color: ink, fontWeight: FontWeight.w800)),
                      Wrap(spacing: 6, children: [
                        for (final topic in LocalTopic.values)
                          if (local.any(topic.matches))
                            ActionChip(
                                label: Text(
                                    '${topic.label(t)} · ${local.where(topic.matches).length}'),
                                onPressed: () => _select(topic))
                      ]),
                    ],
                    if (snap.hasData && matches.isEmpty && nearby != null)
                      _spotlight(nearby, t),
                    if (snap.hasData && matches.length < 3) _ideas(t),
                    if (repo.hasMoreRequests && matches.length <= limit)
                      TextButton(
                          onPressed: busy ? null : more,
                          child:
                              Text(busy ? t.feedLoadingOlder : t.arrivalMore)),
                    const SizedBox(height: 6),
                    FilledButton.icon(
                        onPressed: () => showNewListing(context,
                            initialSkill: selected.skills.first),
                        icon: const Icon(Icons.add_rounded),
                        label: Text('${t.addRequest} · ${selected.label(t)}')),
                    const SizedBox(height: 22),
                    if (matches.isNotEmpty && nearby != null)
                      _spotlight(nearby, t),
                    OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => CommunitiesScreen(
                                    city: widget.city, localOnly: true))),
                        icon: const Icon(Icons.groups_outlined),
                        label: Text('${t.communitiesTitle} · ${widget.city}')),
                  ]);
            }));
  }

  Widget _spotlight(NearbyGroup pick, AppLocalizations t) {
    final heading = switch (pick.reason) {
      GroupReason.area => t.groupSameCity,
      GroupReason.listing => t.groupWithListing,
      _ => '${t.communitiesTitle} · ${selected.label(t)}',
    };
    return GroupSpotlight(pick.group,
        heading: heading,
        art: pick.reason == GroupReason.area ? 'social' : selected.art,
        open: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) =>
                CommunityDetailScreen(communityId: pick.group.id))));
  }
}
