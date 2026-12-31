import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'request_form.dart';

enum ArrivalTopic {
  language('education',
      ['conversation_practice', 'dutch', 'english', 'turkish', 'german']),
  home('home_repair', [
    'furniture_assembly',
    'moving_help',
    'moving_transport',
    'heavy_lifting',
    'small_repairs'
  ]),
  bike('vehicle', ['bike_repair', 'cycling_tour']),
  social('social', ['walking_buddy']);

  final String art;
  final List<String> skills;
  const ArrivalTopic(this.art, this.skills);

  String label(AppLocalizations t) => switch (this) {
        language => t.arrivalLanguage,
        home => t.arrivalHome,
        bike => t.arrivalBike,
        social => t.arrivalSocial,
      };

  bool matches(RequestModel r) =>
      skills.contains(r.subcategory) ||
      (this == social && r.offerCategory == 'social');
}

class ArrivalEntry extends StatelessWidget {
  final String city, country;
  final Widget? group;
  const ArrivalEntry(
      {super.key, required this.city, required this.country, this.group});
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
                    builder: (_) => ArrivalScreen(
                        city: city, country: country, group: group))),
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
  final Widget? group;
  const ArrivalScreen(
      {super.key, required this.city, required this.country, this.group});
  @override
  ConsumerState<ArrivalScreen> createState() => _ArrivalState();
}

class _ArrivalState extends ConsumerState<ArrivalScreen> {
  ArrivalTopic selected = ArrivalTopic.language;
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
              final local = (snap.data ?? const <RequestModel>[])
                  .where((r) =>
                      r.isOpen &&
                      !r.isExpired &&
                      !store.isBlocked(r.ownerId) &&
                      r.city.trim().toLowerCase() ==
                          widget.city.trim().toLowerCase() &&
                      (widget.country.isEmpty ||
                          r.countryCode.isEmpty ||
                          r.countryCode == widget.country))
                  .toList();
              final matches = local.where(selected.matches).toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
              return ListView(padding: sectionInsets(context), children: [
                Text(t.arrivalWeek,
                    style: TextStyle(
                        color: ink,
                        fontSize: 28,
                        height: 1.1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -.8)),
                const SizedBox(height: 18),
                LayoutBuilder(builder: (context, c) {
                  final columns = c.maxWidth >= 620 ? 4 : 2;
                  return Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final topic in ArrivalTopic.values)
                      SizedBox(
                          width: (c.maxWidth - (columns - 1) * 10) / columns,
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
                                      onTap: () =>
                                          setState(() => selected = topic),
                                      child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 12, horizontal: 6),
                                          child: Column(children: [
                                            CategoryArt(topic.art, size: 54),
                                            const SizedBox(height: 8),
                                            SizedBox(
                                                height: 24,
                                                child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(topic.label(t),
                                                        style: TextStyle(
                                                            fontSize: 16,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: selected ==
                                                                    topic
                                                                ? Colors.white
                                                                : ink)))),
                                            Text(
                                                t.mapListingsCount(local
                                                    .where(topic.matches)
                                                    .length),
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
                if (!snap.hasData)
                  const LinearProgressIndicator()
                else if (matches.isEmpty)
                  Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(t.arrivalEmpty,
                          style: TextStyle(color: ink, height: 1.5)))
                else
                  for (final r in matches)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                            color: AppColors.surfaceOf(context),
                            clipBehavior: Clip.antiAlias,
                            borderRadius: BorderRadius.circular(18),
                            child: InkWell(
                                onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                        builder: (_) =>
                                            RequestDetailScreen(request: r))),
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
                                                    : Icons.front_hand_outlined,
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
                                                        color:
                                                            AppColors.primaryOf(
                                                                context),
                                                        fontWeight:
                                                            FontWeight.w700))),
                                            Icon(Icons.arrow_forward_rounded,
                                                color: ink, size: 20),
                                          ]),
                                          const SizedBox(height: 6),
                                          Text(r.displayTitle(context),
                                              style: TextStyle(
                                                  color: ink,
                                                  fontSize: 19,
                                                  fontWeight: FontWeight.w800)),
                                          const SizedBox(height: 4),
                                          Text(
                                              r.sampleCopy(context)?.body ??
                                                  r.description,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  color: ink, height: 1.4)),
                                        ]))))),
                if (repo.hasMoreRequests)
                  TextButton(
                      onPressed: busy ? null : more,
                      child: Text(t.arrivalMore)),
                const SizedBox(height: 6),
                FilledButton.icon(
                    onPressed: () => showDialog<bool>(
                        context: context,
                        builder: (_) => RequestFormDialog(
                            initialSkill: selected.skills.first)),
                    icon: const Icon(Icons.add_rounded),
                    label: Text('${t.addRequest} · ${selected.label(t)}')),
                const SizedBox(height: 22),
                if (widget.group != null) widget.group!,
                OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const CommunitiesScreen())),
                    icon: const Icon(Icons.groups_outlined),
                    label: Text(t.communitiesTitle)),
              ]);
            }));
  }
}
