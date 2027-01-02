import '../widgets/page_footer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/demo/demo_store.dart';
import '../../core/models/reward_model.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/elver_feed.dart';
import '../widgets/safety_menu.dart';
import '../widgets/section_page.dart';

List<RewardModel> receivedReviews(String uid, Iterable<RewardModel> rows) =>
    reviewHistory(uid, rows, sent: false);

List<RewardModel> reviewHistory(String uid, Iterable<RewardModel> rows,
        {required bool sent}) =>
    rows
        .where((r) =>
            uid.isNotEmpty &&
            (sent ? r.fromUid : r.toUid) == uid &&
            r.fromUid.isNotEmpty &&
            r.toUid.isNotEmpty &&
            r.fromUid != r.toUid &&
            r.stars >= 1 &&
            r.stars <= 5)
        .toList()
      ..sort((a, b) {
        final time = b.createdAt.compareTo(a.createdAt);
        return time != 0 ? time : b.id.compareTo(a.id);
      });

String reviewAverage(BuildContext context, List<RewardModel> rows) =>
    rows.isEmpty
        ? '—'
        : NumberFormat('0.0', Localizations.localeOf(context).languageCode)
            .format(rows.fold<int>(0, (sum, r) => sum + r.stars) / rows.length);

class MyReviewsScreen extends ConsumerStatefulWidget {
  const MyReviewsScreen({super.key});
  @override
  ConsumerState<MyReviewsScreen> createState() => _MyReviewsScreenState();
}

class _MyReviewsScreenState extends ConsumerState<MyReviewsScreen> {
  String get viewer =>
      DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();
  late final uid = viewer;
  bool sent = false;
  bool written = false;
  int? stars;
  void _switch(bool value) {
    if (sent == value) return;
    setState(() {
      sent = value;
      written = false;
      stars = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    final muted = AppColors.mutedOf(context);
    final date = DateFormat.yMMMd(Localizations.localeOf(context).languageCode);
    return Scaffold(
        backgroundColor: feedSurface(context),
        appBar: sectionBar(context, t.trustHeading),
        body: Column(children: [
          Padding(
              padding: sectionInsets(context, bottom: 4),
              child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      selected: {sent},
                      segments: [
                        ButtonSegment(
                            value: false, label: Text(t.reviewsReceived)),
                        ButtonSegment(value: true, label: Text(t.reviewsSent))
                      ],
                      onSelectionChanged: (v) => _switch(v.single)))),
          Expanded(
              child: Consumer(
                  key: ValueKey(sent),
                  builder: (context, ref, _) {
                    if (uid.isEmpty || viewer != uid) {
                      return const SizedBox.shrink();
                    }
                    final provider = reviewPagesProvider((uid, sent));
                    final snap = ref.watch(provider);
                    if (snap.hasError) {
                      return Center(
                          child: TextButton.icon(
                              onPressed: () => ref.invalidate(provider),
                              icon: const Icon(Icons.refresh),
                              label: Text(t.commonRetry)));
                    }
                    final page = snap.asData?.value;
                    if (page == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final rows = reviewHistory(uid, page.rows, sent: sent);
                    final visible = rows
                        .where((r) =>
                            (!written || r.comment.trim().isNotEmpty) &&
                            (stars == null || stars == r.stars))
                        .toList();
                    return ListView.builder(
                        padding: sectionInsets(context),
                        itemCount: 2 + visible.length,
                        itemBuilder: (context, index) {
                          if (index == visible.length + 1) {
                            return PageFooter(page, t.moreReviews);
                          }
                          if (index == 0) {
                            return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (DemoStore.instance.demoMode)
                                    Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 8),
                                        child: Text(t.demoMode,
                                            style: TextStyle(
                                                color: muted,
                                                fontWeight: FontWeight.w700))),
                                  Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                          color: feedInk,
                                          borderRadius:
                                              BorderRadius.circular(22)),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (!page.complete)
                                              Text(t.loadedReviews(rows.length),
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.w800))
                                            else if (rows.isEmpty)
                                              Text(
                                                  sent
                                                      ? t.reviewsNoneSent
                                                      : t.noReviewsYet,
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 19,
                                                      fontWeight:
                                                          FontWeight.w800))
                                            else ...[
                                              Row(children: [
                                                const Icon(Icons.star_rounded,
                                                    color: Color(0xffffbd62),
                                                    size: 30),
                                                const SizedBox(width: 6),
                                                Text(
                                                    reviewAverage(
                                                        context, rows),
                                                    style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 30,
                                                        fontWeight:
                                                            FontWeight.w900)),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                    child: Text(
                                                        '${t.reviewsLabel} · ${rows.length}',
                                                        style: const TextStyle(
                                                            color: Colors.white,
                                                            fontWeight:
                                                                FontWeight
                                                                    .w700))),
                                              ]),
                                              const SizedBox(height: 8),
                                              for (int i = 5; i >= 1; i--)
                                                _bar(
                                                    i,
                                                    rows
                                                        .where(
                                                            (r) => r.stars == i)
                                                        .length,
                                                    rows.length),
                                            ],
                                            const SizedBox(height: 10),
                                            Text(
                                                sent
                                                    ? t.reviewsGivenHint
                                                    : t.trustExplanation,
                                                style: const TextStyle(
                                                    color: Color(0xffdef5e9),
                                                    height: 1.35)),
                                          ])),
                                  const SizedBox(height: 12),
                                  Text(
                                      page.complete
                                          ? t.reviewsScope
                                          : t.reviewsPartialScope,
                                      style: TextStyle(
                                          color: muted, height: 1.35)),
                                  if (rows.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Wrap(spacing: 8, children: [
                                      if (!page.complete)
                                        for (var i = 5; i >= 1; i--)
                                          FilterChip(
                                              key: ValueKey('review-stars-$i'),
                                              label: Text('$i ★'),
                                              selected: stars == i,
                                              onSelected: (yes) => setState(
                                                  () =>
                                                      stars = yes ? i : null)),
                                      FilterChip(
                                          selected: written,
                                          onSelected: (v) =>
                                              setState(() => written = v),
                                          label: Text(t.writtenOnly)),
                                      if (page.complete && stars != null)
                                        InputChip(
                                            label: Text('$stars ★'),
                                            onDeleted: () =>
                                                setState(() => stars = null)),
                                    ]),
                                    if (visible.isEmpty && page.complete)
                                      Text(
                                          stars == null
                                              ? t.noComments
                                              : t.reviewMatchesEmpty,
                                          style: TextStyle(color: muted)),
                                  ],
                                  const SizedBox(height: 12),
                                ]);
                          }
                          final r = visible[index - 1];
                          return Card(
                              color: AppColors.surfaceOf(context),
                              elevation: 0,
                              margin: const EdgeInsets.only(bottom: 10),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  side: BorderSide(
                                      color: AppColors.borderOf(context))),
                              child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 10, 10, 14),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(children: [
                                          Expanded(
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                Semantics(
                                                    label: '${r.stars} / 5',
                                                    child: Row(children: [
                                                      for (int j = 1;
                                                          j <= 5;
                                                          j++)
                                                        Icon(
                                                            j <= r.stars
                                                                ? Icons
                                                                    .star_rounded
                                                                : Icons
                                                                    .star_outline_rounded,
                                                            color: AppColors
                                                                .amberOf(
                                                                    context),
                                                            size: 19)
                                                    ])),
                                                Text(date.format(r.createdAt),
                                                    style: TextStyle(
                                                        color: muted,
                                                        fontSize: 12)),
                                              ])),
                                          if (!sent)
                                            IconButton(
                                                tooltip: t.report,
                                                icon: const Icon(
                                                    Icons.flag_outlined,
                                                    size: 19),
                                                onPressed: () =>
                                                    showReportDialog(context,
                                                        listingId: r.requestId,
                                                        ownerId: r.fromUid,
                                                        reporterId: uid,
                                                        targetType: 'rating',
                                                        targetId: r.id)),
                                        ]),
                                        if (r.comment.trim().isNotEmpty)
                                          Padding(
                                              padding: const EdgeInsets.only(
                                                  top: 10, right: 6),
                                              child: Text(r.comment.trim(),
                                                  style: TextStyle(
                                                      color: ink,
                                                      height: 1.45))),
                                      ])));
                        });
                  }))
        ]));
  }

  Widget _bar(int value, int count, int total) {
    final selected = stars == value;
    final color = selected ? const Color(0xffffbd62) : Colors.white;
    void toggle() => setState(() => stars = selected ? null : value);
    return Semantics(
        label: '$value / 5 · $count',
        button: true,
        selected: selected,
        enabled: count > 0 || selected,
        excludeSemantics: true,
        onTap: count > 0 || selected ? toggle : null,
        child: Material(
            color: selected ? Colors.white12 : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
                key: ValueKey('review-stars-$value'),
                borderRadius: BorderRadius.circular(10),
                onTap: count > 0 || selected ? toggle : null,
                child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    child: Row(children: [
                      Text('$value',
                          style: TextStyle(
                              color: color, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 4),
                      Icon(Icons.star_rounded, size: 15, color: color),
                      const SizedBox(width: 10),
                      Expanded(
                          child: LinearProgressIndicator(
                              value: count / total,
                              color: const Color(0xffffbd62),
                              backgroundColor: Colors.white24,
                              minHeight: 7,
                              borderRadius: BorderRadius.circular(8))),
                      const SizedBox(width: 12),
                      Text('$count', style: TextStyle(color: color)),
                      const SizedBox(width: 5),
                      Icon(
                          selected
                              ? Icons.close_rounded
                              : Icons.chevron_right_rounded,
                          size: 16,
                          color: count > 0 || selected
                              ? color
                              : Colors.transparent)
                    ])))));
  }
}
