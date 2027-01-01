import 'package:flutter/material.dart';
import '../../core/models/community_model.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'category_art.dart';
import 'category_style.dart';
import 'elver_feed.dart';

const desktopFeedWidth = 1180.0;

class DesktopMenu extends StatelessWidget {
  final Widget topBar;
  final int tab, unread;
  final ValueChanged<int> select;
  final VoidCallback create;
  const DesktopMenu(
      {super.key,
      required this.topBar,
      required this.tab,
      required this.unread,
      required this.select,
      required this.create});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final labels = [t.navHome, t.navMap, t.navConnections, t.navProfile];
    final icons = [
      Icons.home_outlined,
      Icons.map_outlined,
      Icons.chat_bubble_outline_rounded,
      Icons.person_outline_rounded
    ];
    return Container(
        height: 74,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: feedSurface(context),
            border:
                Border(bottom: BorderSide(color: AppColors.borderOf(context)))),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: desktopFeedWidth),
            child: Row(children: [
              Expanded(flex: 4, child: topBar),
              const SizedBox(width: 24),
              Expanded(
                  flex: 6,
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(children: [
                        for (int i = 0; i < labels.length; i++)
                          Semantics(
                              selected: tab == i,
                              child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                      foregroundColor: tab == i
                                          ? Colors.white
                                          : feedForeground(context),
                                      backgroundColor: tab == i
                                          ? const Color(0xff105b49)
                                          : null,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 16, vertical: 16)),
                                  onPressed: () => select(i),
                                  icon: Badge(
                                      isLabelVisible: i == 2 && unread > 0,
                                      backgroundColor: feedOrange,
                                      child: Icon(icons[i], size: 21)),
                                  label: Text(labels[i],
                                      style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700)))),
                        const SizedBox(width: 14),
                        FilledButton.icon(
                            style: FilledButton.styleFrom(
                                backgroundColor: feedOrange,
                                foregroundColor: feedInk,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 16)),
                            onPressed: create,
                            icon: const Icon(Icons.add_rounded),
                            label: Text(t.addRequest,
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800))),
                      ]))),
            ])));
  }
}

class GroupSpotlight extends StatelessWidget {
  final CommunityModel group;
  final VoidCallback open;
  final String? heading;
  final String art;
  const GroupSpotlight(this.group,
      {super.key, required this.open, this.heading, this.art = 'social'});
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Material(
            color: const Color(0xffffebce),
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: open,
                child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            CategoryArt(art, size: 62),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(heading ?? t.communitiesTitle,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          color: Color(0xff93430d),
                                          fontWeight: FontWeight.w800)),
                                  Text(group.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 19,
                                          height: 1.16,
                                          color: feedInk,
                                          fontWeight: FontWeight.w900)),
                                ])),
                          ]),
                          const SizedBox(height: 10),
                          Text(
                              '${t.communityMembersCount(group.memberCount)} · ${group.isApproval ? t.approvalBadge : t.groupOpen}',
                              style: const TextStyle(
                                  color: feedInk,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13)),
                          if (group.description.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(group.description,
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 14,
                                    height: 1.4,
                                    color: Color(0xff364b40))),
                          ],
                          const SizedBox(height: 12),
                          Row(children: [
                            const Icon(Icons.location_on_outlined,
                                size: 17, color: feedInk),
                            const SizedBox(width: 4),
                            Expanded(
                                child: Text(group.areaLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: feedInk,
                                        fontWeight: FontWeight.w700))),
                            const Icon(Icons.arrow_forward_rounded,
                                color: feedInk, size: 20),
                          ])
                        ])))));
  }
}

class NeighbourhoodPanel extends StatelessWidget {
  final Map<String, int> counts;
  final String category;
  final ValueChanged<String> onCategory;
  final bool favorites;
  final VoidCallback onFavorites, onSaved, onCommunities;
  final Widget? spotlight;
  const NeighbourhoodPanel(
      {super.key,
      required this.counts,
      required this.category,
      required this.onCategory,
      required this.favorites,
      required this.onFavorites,
      required this.onSaved,
      required this.onCommunities,
      this.spotlight});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    final topics = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount == 0 ? a.compareTo(b) : byCount;
      });
    final shown = topics.take(4).toList();
    if (category != 'all' && !shown.contains(category)) {
      shown.insert(0, category);
    }
    Widget link(String label, IconData icon, VoidCallback tap,
            {bool active = false}) =>
        ListTile(
            leading: Icon(icon, color: active ? feedOrange : ink),
            title: Text(label,
                style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
            trailing: Icon(Icons.chevron_right_rounded, color: ink, size: 20),
            onTap: tap);
    Widget card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
            border: Border.all(color: AppColors.borderOf(context)),
            borderRadius: BorderRadius.circular(22)),
        child: Material(
            color: AppColors.surfaceOf(context),
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(22),
            child: Column(children: children)));
    return ListView(
        primary: false,
        padding: const EdgeInsets.only(top: 22, bottom: 24),
        children: [
          if (spotlight != null) spotlight!,
          if (shown.isNotEmpty)
            card([
              Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                  child: Row(children: [
                    Expanded(
                        child: Text(t.feedTopics,
                            style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                color: ink))),
                  ])),
              for (final key in shown.take(4))
                ListTile(
                    selected: key == category,
                    selectedTileColor: feedOrange.withAlpha(30),
                    leading: CategoryArt(key, size: 42),
                    title: Text(localizedCategory(context, key),
                        style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 15)),
                    trailing: key == category
                        ? Icon(Icons.close_rounded, color: ink, size: 18)
                        : Text('${counts[key]}',
                            style: TextStyle(
                                color: ink, fontWeight: FontWeight.w800)),
                    onTap: () => onCategory(key == category ? 'all' : key)),
              const SizedBox(height: 10),
            ]),
          card([
            link(t.communitiesTitle, Icons.groups_outlined, onCommunities),
            link(
                t.favorites,
                favorites
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                onFavorites,
                active: favorites),
            link(t.savedSearches, Icons.bookmarks_outlined, onSaved),
          ]),
        ]);
  }
}
