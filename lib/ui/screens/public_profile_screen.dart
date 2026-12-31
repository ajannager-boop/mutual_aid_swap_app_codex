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
import '../widgets/neighbour_history.dart';
import '../../core/models/user_model.dart';
import '../../core/providers.dart';

import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_style.dart';
import 'moderation_screen.dart' show showWarnDialog;
import 'request_detail_screen.dart';

/// Public information and the viewer's own shared history.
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
  late final Stream<List<RequestModel>> _requests;

  @override
  void initState() {
    super.initState();
    _adminFuture =
        ref.read(moderationRepositoryProvider).isAdmin(currentFirebaseUid());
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
          // Keep the listings subscription mounted as the history card resizes.
          : ListView(padding: sectionInsets(context), children: [
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
                                  Localizations.localeOf(context).languageCode)
                              .format(user.createdAt)),
                          style: TextStyle(color: muted))),
                NeighbourHistory(widget.uid),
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
                                  maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: Text(r.subcategory.isEmpty
                                  ? localizedCategory(context, r.offerCategory)
                                  : localizedSkill(context, r.subcategory)),
                              trailing: const Icon(Icons.chevron_right_rounded),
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
                                                  content: Text(
                                                      l10n.actionFailedRetry)));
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
              ]),
            ]),
    );
  }

  Widget _sectionTitle(String title, Color text) => Text(title,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: text));
}
