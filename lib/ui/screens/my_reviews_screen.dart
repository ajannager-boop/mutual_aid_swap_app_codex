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
    rows
        .where((r) =>
            uid.isNotEmpty &&
            r.toUid == uid &&
            r.fromUid.isNotEmpty &&
            r.fromUid != uid &&
            r.stars >= 1 &&
            r.stars <= 5)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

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
  Stream<List<RewardModel>> _load() =>
      ref.read(ratingRepositoryProvider).watchRatingsFor(uid);
  late Stream<List<RewardModel>> stream = _load();
  bool written = false;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    final muted = AppColors.mutedOf(context);
    final date = DateFormat.yMMMd(Localizations.localeOf(context).languageCode);
    return Scaffold(
        backgroundColor: feedSurface(context),
        appBar: sectionBar(context, t.myReviews),
        body: StreamBuilder<List<RewardModel>>(
            stream: stream,
            builder: (ctx, snap) {
              if (uid.isEmpty || viewer != uid) return const SizedBox.shrink();
              if (snap.hasError) {
                return Center(
                    child: TextButton.icon(
                        onPressed: () => setState(() => stream = _load()),
                        icon: const Icon(Icons.refresh),
                        label: Text(t.commonRetry)));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = receivedReviews(uid, snap.data!);
              final visible = written
                  ? rows.where((r) => r.comment.trim().isNotEmpty).toList()
                  : rows;
              return ListView.builder(
                  padding: sectionInsets(context),
                  itemCount: 1 + visible.length,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (DemoStore.instance.demoMode)
                              Text(t.demoMode,
                                  style: TextStyle(
                                      color: muted,
                                      fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                    color: feedInk,
                                    borderRadius: BorderRadius.circular(22)),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (rows.isEmpty)
                                        Text(t.noReviewsYet,
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 19,
                                                fontWeight: FontWeight.w800))
                                      else ...[
                                        Row(children: [
                                          const Icon(Icons.star_rounded,
                                              color: Color(0xffffbd62),
                                              size: 30),
                                          const SizedBox(width: 8),
                                          Text(reviewAverage(context, rows),
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 32,
                                                  fontWeight: FontWeight.w900)),
                                          const SizedBox(width: 14),
                                          Expanded(
                                              child: Text(
                                                  '${t.reviewsLabel} · ${rows.length}',
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.w700))),
                                        ]),
                                        const SizedBox(height: 12),
                                        for (int i = 5; i >= 1; i--)
                                          _bar(
                                              i,
                                              rows
                                                  .where((r) => r.stars == i)
                                                  .length,
                                              rows.length),
                                      ],
                                      const SizedBox(height: 12),
                                      Text(t.trustExplanation,
                                          style: const TextStyle(
                                              color: Color(0xffdef5e9),
                                              height: 1.45)),
                                    ])),
                            const SizedBox(height: 14),
                            Text(t.reviewsScope,
                                style: TextStyle(color: muted, height: 1.45)),
                            if (rows.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: FilterChip(
                                      selected: written,
                                      onSelected: (v) =>
                                          setState(() => written = v),
                                      label: Text(t.writtenOnly))),
                              if (visible.isEmpty)
                                Text(t.noComments,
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
                            side:
                                BorderSide(color: AppColors.borderOf(context))),
                        child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 10, 14),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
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
                                                for (int j = 1; j <= 5; j++)
                                                  Icon(
                                                      j <= r.stars
                                                          ? Icons.star_rounded
                                                          : Icons
                                                              .star_outline_rounded,
                                                      color: AppColors.amberOf(
                                                          context),
                                                      size: 19)
                                              ])),
                                          Text(date.format(r.createdAt),
                                              style: TextStyle(
                                                  color: muted, fontSize: 12)),
                                        ])),
                                    IconButton(
                                        tooltip: t.report,
                                        icon: const Icon(Icons.flag_outlined,
                                            size: 19),
                                        onPressed: () => showReportDialog(
                                            context,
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
                                                color: ink, height: 1.45))),
                                ])));
                  });
            }));
  }

  Widget _bar(int stars, int count, int total) => Semantics(
      label: '$stars ★ · $count',
      excludeSemantics: true,
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Text('$stars', style: const TextStyle(color: Colors.white)),
            const SizedBox(width: 10),
            Expanded(
                child: LinearProgressIndicator(
                    value: count / total,
                    color: const Color(0xffffbd62),
                    backgroundColor: Colors.white24,
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(8))),
            SizedBox(
                width: 38,
                child: Text('$count',
                    textAlign: TextAlign.end,
                    style: const TextStyle(color: Colors.white))),
          ])));
}
