import '../widgets/neighbour_card.dart';
import '../widgets/category_art.dart';
import '../widgets/section_page.dart';
import '../widgets/elver_feed.dart';
import 'package:flutter/material.dart';
import '../../core/demo_listing_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/demo/demo_store.dart';
import '../../core/models/request_model.dart';
import '../../core/models/reward_model.dart';
import '../../core/models/user_model.dart';
import '../../core/providers.dart';

import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_style.dart';
import '../widgets/safety_menu.dart';
import 'moderation_screen.dart' show showWarnDialog;
import 'request_detail_screen.dart';

/// Public profile: who this person is, what they can offer, how
/// others rated them. Approximate city only — never exact location,
/// email or phone (those stay private / shared in chat by choice).
class PublicProfileScreen extends ConsumerStatefulWidget {
  final String uid;
  final String fallbackName;

  const PublicProfileScreen({
    super.key,
    required this.uid,
    this.fallbackName = '',
  });

  @override
  ConsumerState<PublicProfileScreen> createState() =>
      _PublicProfileScreenState();
}

class _PublicProfileScreenState extends ConsumerState<PublicProfileScreen> {
  UserModel? _user;
  bool _loading = true;
  bool _more = false;
  bool _known = false;
  late final Future<bool> _adminFuture;
  Future<int>? _warningCount;
  late final Stream<List<RewardModel>> _ratings;
  late final Stream<List<RequestModel>> _requests;

  @override
  void initState() {
    super.initState();
    _adminFuture =
        ref.read(moderationRepositoryProvider).isAdmin(currentFirebaseUid());
    _ratings = ref.read(ratingRepositoryProvider).watchRatingsFor(widget.uid);
    _requests = ref.read(requestRepositoryProvider).watchRequests();
    _load();
  }

  Future<void> _load() async {
    UserModel? user;
    if (DemoStore.instance.demoMode && widget.uid == DemoStore.demoUid) {
      user = DemoStore.instance.demoUser();
    } else {
      try {
        user = await ref.read(userRepositoryProvider).getUser(widget.uid);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _known = user != null;
      _user = user ?? UserModel(uid: widget.uid, name: widget.fallbackName);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    final user = _user;
    final demo = DemoStore.instance.demoMode;
    final bio = demo
        ? switch (widget.uid) {
            'seed-demo-2' => l10n.bikeBio,
            'seed-demo-3' => l10n.shopBio,
            'seed-demo-group' => l10n.walkBio,
            'seed-demo-5' => l10n.coffeeBio,
            _ => user?.bio ?? ''
          }
        : user?.bio ?? '';
    return Scaffold(
      backgroundColor: feedSurface(context),
      appBar: sectionBar(context, l10n.viewProfile),
      body: _loading || user == null
          ? const Center(child: CircularProgressIndicator())
          : StreamBuilder<List<RewardModel>>(
              stream: _ratings,
              builder: (context, reviews) {
                final ratings = [...(reviews.data ?? const <RewardModel>[])]
                  ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
                final avg = ratings.isEmpty
                    ? 0.0
                    : ratings.fold<int>(0, (s, r) => s + r.stars) /
                        ratings.length;
                return ListView(padding: sectionInsets(context), children: [
                  NeighbourCard(
                      name: user.name,
                      city: user.city,
                      bio: bio,
                      languages: user.languages,
                      skills: user.skills,
                      demo: demo,
                      verified: user.emailVerified),
                  if (!demo && _known)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                            l10n.memberSince(DateFormat.yMMMM(
                                    Localizations.localeOf(context)
                                        .languageCode)
                                .format(user.createdAt)),
                            style: TextStyle(color: muted))),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      _stat(
                          surface,
                          text,
                          muted,
                          Icons.star_rounded,
                          ratings.isEmpty ? '—' : avg.toStringAsFixed(1),
                          l10n.statRating),
                      const SizedBox(width: 10),
                      _stat(
                          surface,
                          text,
                          muted,
                          Icons.volunteer_activism_rounded,
                          _known ? '${user.helpGiven}' : '—',
                          l10n.completedHelpsLabel),
                      const SizedBox(width: 10),
                      _stat(
                          surface,
                          text,
                          muted,
                          Icons.rate_review_rounded,
                          reviews.hasData ? '${ratings.length}' : '—',
                          l10n.reviewsLabel),
                    ],
                  ),
                  // Admin-only: warning count + warn action. Never
                  // shown to regular users (rules also block reads).
                  FutureBuilder<bool>(
                    future: _adminFuture,
                    builder: (context, adminSnap) {
                      if (adminSnap.data != true) {
                        return const SizedBox.shrink();
                      }
                      _warningCount ??= ref
                          .read(moderationRepositoryProvider)
                          .warningsFor(widget.uid)
                          .then((w) => w.length);
                      return Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded,
                                size: 18, color: Color(0xFFEF6C00)),
                            const SizedBox(width: 8),
                            FutureBuilder<int>(
                              future: _warningCount,
                              builder: (context, countSnap) => Text(
                                l10n.warningsCount(countSnap.data ?? 0),
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: text),
                              ),
                            ),
                            const Spacer(),
                            FilledButton.tonal(
                              onPressed: () async {
                                final sent = await showWarnDialog(context, ref,
                                    uid: widget.uid, name: user.name);
                                if (sent && mounted) {
                                  setState(() => _warningCount = null);
                                }
                              },
                              child: Text(l10n.warnUser),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 22),
                  _sectionTitle(l10n.publicPosts, text),
                  const SizedBox(height: 8),
                  StreamBuilder<List<RequestModel>>(
                      stream: _requests,
                      builder: (context, snap) {
                        if (snap.hasError) return Text(l10n.actionFailedRetry);
                        if (!snap.hasData) {
                          return const LinearProgressIndicator();
                        }
                        if (DemoStore.instance.isBlocked(user.uid)) {
                          return Text(l10n.listingLinkBlocked);
                        }
                        final mine = (snap.data ?? const <RequestModel>[])
                            .where((r) =>
                                r.ownerId == user.uid &&
                                !r.isCommunityOnly &&
                                r.isOpen &&
                                !r.isExpired)
                            .toList();
                        final repo = ref.read(requestRepositoryProvider);
                        return Column(children: [
                          if (mine.isEmpty && !repo.hasMoreRequests)
                            Text(l10n.noActiveListings,
                                style: TextStyle(color: muted)),
                          for (final r in mine)
                            Card(
                              color: surface,
                              child: ListTile(
                                leading: CategoryArt(r.offerCategory, size: 52),
                                title: Text(r.displayTitle(context),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                                subtitle: Text(r.subcategory.isEmpty
                                    ? localizedCategory(
                                        context, r.offerCategory)
                                    : localizedSkill(context, r.subcategory)),
                                trailing:
                                    const Icon(Icons.chevron_right_rounded),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        RequestDetailScreen(request: r),
                                  ),
                                ),
                              ),
                            ),
                          if (repo.hasMoreRequests)
                            OutlinedButton(
                                onPressed: _more
                                    ? null
                                    : () async {
                                        setState(() => _more = true);
                                        try {
                                          await repo.loadMoreRequests();
                                        } catch (_) {
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(SnackBar(
                                                    content: Text(l10n
                                                        .actionFailedRetry)));
                                          }
                                        } finally {
                                          if (mounted) {
                                            setState(() => _more = false);
                                          }
                                        }
                                      },
                                child: Text(l10n.arrivalMore))
                        ]);
                      }),
                  const SizedBox(height: 24),
                  SectionIntro(
                      l10n.trustHeading, l10n.trustExplanation, 'care'),
                  const SizedBox(height: 12),
                  if (reviews.hasError)
                    Text(l10n.actionFailedRetry)
                  else if (!reviews.hasData)
                    const LinearProgressIndicator()
                  else if (ratings.isEmpty)
                    Text(l10n.noReviewsYet, style: TextStyle(color: muted))
                  else
                    Column(
                      children: [
                        for (final r in ratings)
                          Card(
                            color: surface,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      for (var i = 0; i < 5; i++)
                                        Icon(
                                          i < r.stars
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          size: 16,
                                          color: const Color(0xFFFFB300),
                                        ),
                                      const Spacer(),
                                      Text(
                                        DateFormat.yMMMd(
                                                Localizations.localeOf(context)
                                                    .languageCode)
                                            .format(r.createdAt),
                                        style: TextStyle(
                                            fontSize: 12, color: muted),
                                      ),
                                      if (r.fromUid.isNotEmpty &&
                                          r.fromUid !=
                                              (DemoStore.instance.demoMode
                                                  ? DemoStore.demoUid
                                                  : currentFirebaseUid()))
                                        IconButton(
                                          tooltip: l10n.report,
                                          icon: const Icon(Icons.flag_outlined,
                                              size: 17),
                                          onPressed: () => showReportDialog(
                                            context,
                                            listingId: r.requestId,
                                            ownerId: r.fromUid,
                                            reporterId:
                                                DemoStore.instance.demoMode
                                                    ? DemoStore.demoUid
                                                    : currentFirebaseUid(),
                                            targetType: 'rating',
                                            targetId: r.id,
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (r.comment.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(r.comment,
                                        style: TextStyle(
                                            fontSize: 14, color: text)),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                ]);
              }),
    );
  }

  Widget _sectionTitle(String title, Color text) => Text(title,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: text));

  Widget _stat(Color surface, Color text, Color muted, IconData icon,
      String value, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppColors.primary, size: 20),
            const SizedBox(height: 4),
            Text(value,
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w800, color: text)),
            Text(label,
                style: TextStyle(fontSize: 11, color: muted),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
