import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/demo/demo_store.dart';
import '../../core/metrics.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/repositories/moderation_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'public_profile_screen.dart';
import 'request_detail_screen.dart';

/// Moderator queue: filed reports with actions to resolve, remove
/// the listing, or ban the listing owner. Visible only to admins
/// (demo mode always, so the flow can be explored).
class ModerationScreen extends ConsumerStatefulWidget {
  const ModerationScreen({super.key});

  @override
  ConsumerState<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends ConsumerState<ModerationScreen> {
  bool _openOnly = true;
  final Map<String, String> _names = {};
  final Map<String, bool> _banned = {};
  // Streams/futures created once in state, not per build.
  late final Stream<List<ReportEntry>> _reports;
  late final Future<PilotMetrics> _metrics;
  late final Stream<List<RequestModel>> _requests;
  final Map<String, Future<List<String>>> _nameFutures = {};
  final Map<String, Future<bool>> _bannedFutures = {};

  @override
  void initState() {
    super.initState();
    _reports = ref.read(moderationRepositoryProvider).watchReports();
    _metrics = ref.read(moderationRepositoryProvider).loadMetrics();
    _requests = ref.read(requestRepositoryProvider).watchRequests();
  }

  Future<List<String>> _namesOf(ReportEntry report) =>
      _nameFutures.putIfAbsent(
          report.id,
          () => Future.wait(
              [_nameOf(report.ownerId), _nameOf(report.reporterId)]));

  Future<bool> _bannedOf(String uid) =>
      _bannedFutures.putIfAbsent(uid, () => _isBanned(uid));

  Future<String> _nameOf(String uid) async {
    final cached = _names[uid];
    if (cached != null) return cached;
    var name = '';
    if (!DemoStore.instance.demoMode) {
      try {
        name = (await ref.read(userRepositoryProvider).getUser(uid))?.name ?? '';
      } catch (_) {}
    }
    if (name.isEmpty) {
      name = switch (uid) {
        'seed-demo-2' => 'Emre K.',
        'seed-demo-5' => 'Jonas B.',
        'seed-demo-7' => 'Ayşe K.',
        'seed-demo-8' => 'Marta V.',
        'seed-demo-group' => 'Elif D.',
        _ => uid.length > 8 ? uid.substring(0, 8) : uid,
      };
    }
    _names[uid] = name;
    return name;
  }

  Future<bool> _isBanned(String uid) async {
    final cached = _banned[uid];
    if (cached != null) return cached;
    final value = await ref.read(moderationRepositoryProvider).isBanned(uid);
    _banned[uid] = value;
    return value;
  }

  String _reasonLabel(AppLocalizations l10n, String reason) => switch (reason) {
        'spam' => l10n.reportReasonSpam,
        'inappropriate' => l10n.reportReasonInappropriate,
        'safety' => l10n.reportReasonSafety,
        'photo' => l10n.reportReasonPhoto,
        _ => l10n.reportReasonOther,
      };

  String _statusLabel(AppLocalizations l10n, String status) => switch (status) {
        'reviewed' => l10n.statusReviewed,
        'dismissed' => l10n.statusDismissed,
        _ => l10n.statusOpen,
      };

  Future<bool> _confirm(String title, String body, String action) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  /// Resolving a report removes it from the Open filter, which
  /// looked like the card vanished. Switch to All and confirm, so
  /// the moderator sees the new status and can still ban/unban.
  Future<void> _resolve(ReportEntry report, String status) async {
    final l10n = AppLocalizations.of(context)!;
    await ref
        .read(moderationRepositoryProvider)
        .setReportStatus(report.id, status);
    if (!mounted) return;
    setState(() => _openOnly = false);
    _snack(status == 'dismissed'
        ? l10n.reportDismissedSnack
        : l10n.reportReviewedSnack);
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Pilot metrics from existing data (counts only, admin view).
  Widget _buildMetrics(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<PilotMetrics>(
      future: _metrics,
      builder: (context, snap) {
        final m = snap.data;
        if (m == null) return const SizedBox.shrink();
        String pct(double v) => '${(v * 100).round()}%';
        final stats = <(String, String)>[
          (l10n.metricsUsers, '${m.users}'),
          (l10n.metricsListings, '${m.listings}'),
          (l10n.metricsOpenListings, '${m.openListings}'),
          (l10n.metricsOffers, '${m.offers}'),
          (l10n.metricsRequests, '${m.requests}'),
          (l10n.metricsApplications, '${m.applications}'),
          (l10n.metricsMatches, '${m.matches}'),
          (l10n.metricsCompleted, '${m.completedHelps}'),
          (l10n.metricsResponseRate, pct(m.responseRate)),
          (l10n.metricsCompletionRate, pct(m.completionRate)),
        ];
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surfaceOf(context),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.metricsTitle,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textOf(context),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 10,
                children: [
                  for (final (label, value) in stats)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          value,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryOf(context),
                          ),
                        ),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.mutedOf(context),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              if (m.referralCounts.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '${l10n.metricsReferrals}: '
                  '${m.referralCounts.entries.map((e) => '${e.key} ${e.value}').join(' · ')}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.mutedOf(context),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.moderation)),
      body: Column(
        children: [
          _buildMetrics(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: Text(l10n.reportsOpen)),
                ButtonSegment(value: false, label: Text(l10n.reportsAll)),
              ],
              selected: {_openOnly},
              onSelectionChanged: (s) => setState(() => _openOnly = s.first),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<ReportEntry>>(
              stream: _reports,
              builder: (context, snap) {
                final all = snap.data ?? const <ReportEntry>[];
                final list = _openOnly
                    ? all.where((r) => r.status == 'open').toList()
                    : all;
                if (list.isEmpty) {
                  return Center(
                      child: Text(l10n.noReports,
                          style: TextStyle(color: muted)));
                }
                // watchReports caps at 200: say so instead of
                // silently truncating the queue.
                final cappedNote = all.length >= 200
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(l10n.resultsCappedNote(200),
                            style: TextStyle(fontSize: 12, color: muted)),
                      )
                    : null;
                return StreamBuilder<List<RequestModel>>(
                  stream: _requests,
                  builder: (context, reqSnap) {
                    final listings = {
                      for (final r in reqSnap.data ?? const <RequestModel>[])
                        r.id: r
                    };
                    return Column(
                      children: [
                        if (cappedNote != null) cappedNote,
                        Expanded(
                          child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: list.length,
                      itemBuilder: (ctx, i) {
                        final report = list[i];
                        final listing = listings[report.listingId];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                                color: AppColors.borderOf(context)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Chip(
                                    label: Text(
                                        _reasonLabel(l10n, report.reason)),
                                                                      ),
                                  const SizedBox(width: 8),
                                  if (report.reason == 'photo' ||
                                      listing?.hasPhoto == true)
                                    Chip(
                                      avatar: const Icon(
                                          Icons.photo_outlined,
                                          size: 15),
                                      label: Text(l10n.photoReportChip),
                                                                          ),
                                  const SizedBox(width: 8),
                                  Chip(
                                    label: Text(
                                        _statusLabel(l10n, report.status)),
                                                                      ),
                                  const Spacer(),
                                  if (report.createdAt != null)
                                    Text(
                                      DateFormat.MMMd(Localizations.localeOf(
                                                  context)
                                              .languageCode)
                                          .format(report.createdAt!),
                                      style: TextStyle(
                                          fontSize: 11, color: muted),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                listing?.title ?? report.listingId,
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: text),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              FutureBuilder<List<String>>(
                                future: _namesOf(report),
                                builder: (ctx, names) {
                                  final owner = names.data?[0] ?? '…';
                                  final reporter = names.data?[1] ?? '…';
                                  return Text(
                                    '${l10n.reportOwner(owner)}\n${l10n.reportedBy(reporter)}',
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        color: muted,
                                        height: 1.4),
                                  );
                                },
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  if (listing != null)
                                    OutlinedButton.icon(
                                      icon: const Icon(
                                          Icons.open_in_new_rounded,
                                          size: 16),
                                      label: Text(l10n.viewListing),
                                      onPressed: () =>
                                          Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => RequestDetailScreen(
                                              request: listing),
                                        ),
                                      ),
                                    ),
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.person_rounded,
                                        size: 16),
                                    label: Text(l10n.viewProfile),
                                    onPressed: () async {
                                      final name =
                                          await _nameOf(report.ownerId);
                                      if (!context.mounted) return;
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => PublicProfileScreen(
                                            uid: report.ownerId,
                                            fallbackName: name,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  if (report.status == 'open') ...[
                                    FilledButton.tonal(
                                      onPressed: () =>
                                          _resolve(report, 'reviewed'),
                                      child: Text(l10n.markReviewed),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          _resolve(report, 'dismissed'),
                                      child: Text(l10n.dismissReport),
                                    ),
                                  ],
                                  TextButton.icon(
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 16),
                                    label: Text(l10n.deleteListing),
                                    style: TextButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFFC62828)),
                                    onPressed: () async {
                                      if (!await _confirm(
                                          l10n.deleteListing,
                                          l10n.deleteListingBody,
                                          l10n.commonDelete)) {
                                        return;
                                      }
                                      await ref
                                          .read(moderationRepositoryProvider)
                                          .deleteListing(report.listingId);
                                      await ref
                                          .read(moderationRepositoryProvider)
                                          .setReportStatus(
                                              report.id, 'reviewed');
                                      if (!mounted) return;
                                      setState(() => _openOnly = false);
                                      _snack(l10n.listingDeleted);
                                    },
                                  ),
                                  if (report.targetType == 'photo' ||
                                      report.targetType == 'message' ||
                                      report.targetType == 'rating')
                                    TextButton.icon(
                                      icon: const Icon(
                                          Icons.delete_sweep_outlined,
                                          size: 16),
                                      label: Text(l10n.deleteReportedContent),
                                      style: TextButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFFC62828)),
                                      onPressed: () async {
                                        if (!await _confirm(
                                            l10n.deleteReportedContent,
                                            l10n.deleteReportedContentBody,
                                            l10n.commonDelete)) {
                                          return;
                                        }
                                        final repo = ref.read(
                                            moderationRepositoryProvider);
                                        switch (report.targetType) {
                                          case 'photo':
                                            await repo.deleteListingPhoto(
                                                report.listingId);
                                          case 'message':
                                            await repo.deleteMessage(
                                              scope: report.scope,
                                              scopeId: report.scopeId,
                                              messageId: report.targetId,
                                            );
                                          case 'rating':
                                            await repo.deleteRating(
                                                report.targetId);
                                        }
                                        await repo.setReportStatus(
                                            report.id, 'reviewed');
                                        if (!mounted) return;
                                        setState(() => _openOnly = false);
                                        _snack(l10n.reportedContentDeleted);
                                      },
                                    ),
                                  FutureBuilder<bool>(
                                    future: _bannedOf(report.ownerId),
                                    builder: (ctx, bannedSnap) {
                                      final banned = bannedSnap.data ?? false;
                                      return TextButton.icon(
                                        icon: Icon(
                                            banned
                                                ? Icons.lock_open_rounded
                                                : Icons.block_rounded,
                                            size: 16),
                                        label: Text(banned
                                            ? l10n.unbanUser
                                            : l10n.banUser),
                                        style: TextButton.styleFrom(
                                            foregroundColor:
                                                const Color(0xFFC62828)),
                                        onPressed: () async {
                                          final name =
                                              await _nameOf(report.ownerId);
                                          if (!banned &&
                                              !await _confirm(
                                                  l10n.banUser,
                                                  l10n.banUserBody(name),
                                                  l10n.banUser)) {
                                            return;
                                          }
                                          final repo = ref.read(
                                              moderationRepositoryProvider);
                                          if (banned) {
                                            await repo
                                                .unbanUser(report.ownerId);
                                            _snack(l10n.userUnbanned);
                                          } else {
                                            await repo.banUser(
                                                report.ownerId, name);
                                            _snack(l10n.userBanned);
                                          }
                                          setState(() =>
                                              _banned[report.ownerId] = !banned);
                                        },
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
