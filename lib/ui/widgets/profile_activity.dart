import '../../core/pagination.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'elver_feed.dart';

/// Keep all three activity shortcuts reachable even with large text.
class ProfileActivity extends StatelessWidget {
  final String listings, helps, rating;
  final int replies;
  final int ratingCount;
  final bool partialRating, partialReplies;
  final VoidCallback onListings, onHelp, onRating, onReplies;
  const ProfileActivity(
      {super.key,
      required this.listings,
      required this.helps,
      required this.rating,
      this.ratingCount = 0,
      this.partialRating = false,
      this.partialReplies = false,
      required this.replies,
      required this.onListings,
      required this.onHelp,
      required this.onRating,
      required this.onReplies});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final count = loadedCount(ratingCount, !partialRating);
    final items = [
      (
        t.myRequests,
        listings,
        Icons.article_outlined,
        AppColors.primaryOf(context),
        onListings,
        t.myRequests
      ),
      (
        t.statHelps,
        helps,
        Icons.volunteer_activism_outlined,
        const Color(0xffde7042),
        onHelp,
        t.completedHelpsLabel
      ),
      (
        ratingCount > 0 ? '${t.statRating} ($count)' : t.statRating,
        rating,
        Icons.star_rounded,
        AppColors.amberOf(context),
        onRating,
        ratingCount > 0 ? '${t.myReviews} · $count' : t.trustHeading
      ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Material(
          color: AppColors.surfaceOf(context),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: AppColors.borderOf(context))),
          child: LayoutBuilder(builder: (context, c) {
            final vertical = c.maxWidth < 280 ||
                MediaQuery.textScalerOf(context).scale(13) > c.maxWidth / 20;
            final sections = <Widget>[];
            for (final item in items) {
              final (label, value, icon, color, action, hint) = item;
              final number = Text(value,
                  style: TextStyle(
                      color: feedForeground(context),
                      fontSize: 20,
                      fontWeight: FontWeight.w900));
              final caption = Text(label,
                  textAlign: vertical ? TextAlign.start : TextAlign.center,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: AppColors.mutedOf(context)));
              final button = Semantics(
                  button: true,
                  label: '$hint · $value',
                  excludeSemantics: true,
                  onTap: action,
                  child: InkWell(
                      onTap: action,
                      child: Padding(
                          padding: EdgeInsets.symmetric(
                              vertical: 14, horizontal: vertical ? 15 : 4),
                          child: vertical
                              ? Row(children: [
                                  Icon(icon, color: color, size: 21),
                                  const SizedBox(width: 10),
                                  Expanded(child: caption),
                                  number,
                                  const SizedBox(width: 8),
                                  Icon(Icons.chevron_right_rounded,
                                      size: 17,
                                      color: AppColors.mutedOf(context))
                                ])
                              : Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                      Icon(icon, color: color, size: 22),
                                      const SizedBox(height: 4),
                                      number,
                                      const SizedBox(height: 3),
                                      caption
                                    ]))));
              if (sections.isNotEmpty) {
                sections.add(vertical
                    ? Divider(height: 1, color: AppColors.borderOf(context))
                    : VerticalDivider(
                        width: 1,
                        indent: 16,
                        endIndent: 16,
                        color: AppColors.borderOf(context)));
              }
              sections.add(vertical ? button : Expanded(child: button));
            }
            if (vertical) return Column(children: sections);
            return IntrinsicHeight(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sections));
          })),
      if (replies > 0) ...[
        const SizedBox(height: 10),
        PendingRepliesTile(
            replies: replies, onReplies: onReplies, partial: partialReplies)
      ],
    ]);
  }
}

class PendingRepliesTile extends StatelessWidget {
  final int replies;
  final VoidCallback onReplies;
  final bool partial;
  const PendingRepliesTile(
      {super.key,
      required this.replies,
      required this.onReplies,
      this.partial = false});
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return Material(
        color: const Color(0xffffefda),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
            onTap: onReplies,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            leading: CircleAvatar(
                radius: 17,
                backgroundColor: feedInk,
                child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(loadedCount(replies, !partial),
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800))))),
            title: Text(t.ownerWaiting,
                style: const TextStyle(
                    color: feedInk, fontSize: 14, fontWeight: FontWeight.w700)),
            trailing: const Icon(Icons.arrow_forward_rounded,
                size: 19, color: feedInk)));
  }
}

class ProfileProgress extends StatelessWidget {
  final List<String> missing;
  final VoidCallback onEdit;
  const ProfileProgress(
      {super.key, required this.missing, required this.onEdit});
  @override
  Widget build(BuildContext context) {
    if (missing.isEmpty) return const SizedBox.shrink();
    final t = AppLocalizations.of(context)!;
    final done = 4 - missing.length;
    return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Material(
            color: AppColors.softOf(context),
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: onEdit,
                child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            Expanded(
                                child: Text(t.profileCompleteTitle,
                                    style: TextStyle(
                                        color: feedForeground(context),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15))),
                            const SizedBox(width: 8),
                            Text('$done / 4',
                                style: TextStyle(
                                    color: AppColors.primaryOf(context),
                                    fontWeight: FontWeight.w800)),
                            Icon(Icons.chevron_right_rounded,
                                color: AppColors.primaryOf(context))
                          ]),
                          const SizedBox(height: 9),
                          LinearProgressIndicator(
                              value: done / 4,
                              color: AppColors.primaryOf(context),
                              backgroundColor: AppColors.surfaceOf(context),
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(6)),
                          const SizedBox(height: 9),
                          Text(missing.join(' · '),
                              style: TextStyle(
                                  color: AppColors.textOf(context),
                                  fontSize: 13,
                                  height: 1.35)),
                        ])))));
  }
}
