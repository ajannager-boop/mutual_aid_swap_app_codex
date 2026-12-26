import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/community_model.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/empty_state.dart';
import '../widgets/interest_flow.dart';
import '../widgets/request_card.dart';
import '../widgets/translatable_text.dart';
import 'communities_screen.dart';
import 'request_detail_screen.dart';

/// Community detail: header + join/leave, owner/moderator
/// announcements (members read), the community's listing feed, and
/// the member list (owner manages moderators / removes members).
class CommunityDetailScreen extends ConsumerStatefulWidget {
  final String communityId;
  const CommunityDetailScreen({super.key, required this.communityId});

  @override
  ConsumerState<CommunityDetailScreen> createState() =>
      _CommunityDetailScreenState();
}

class _CommunityDetailScreenState extends ConsumerState<CommunityDetailScreen> {
  bool _busy = false;
  String _namesKey = '';
  Future<Map<String, String>>? _namesFuture;

  String get _uid => communityUid();

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(AppLocalizations.of(context)!.communityJoinFailed)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, String>> _memberNames(CommunityModel c) async {
    final repo = ref.read(userRepositoryProvider);
    final names = <String, String>{};
    // Bounded: names for the first 50 members (owner first).
    final ids = [
      c.ownerId,
      ...c.memberIds.where((id) => id != c.ownerId),
    ].take(50);
    await Future.wait(ids.map((id) async {
      try {
        final user = await repo.getUser(id);
        if (user != null && user.name.isNotEmpty) names[id] = user.name;
      } catch (_) {}
    }));
    if (c.ownerName.isNotEmpty) names[c.ownerId] = c.ownerName;
    return names;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return StreamBuilder<CommunityModel?>(
      stream: ref
          .watch(communityRepositoryProvider)
          .watchCommunity(widget.communityId),
      builder: (context, snap) {
        final community = snap.data;
        return Scaffold(
          appBar: AppBar(
            title: Text(community?.name ?? l10n.communitiesTitle),
            actions: [
              if (community != null && community.isOwner(_uid))
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'edit') {
                      showCommunityForm(context, ref, existing: community);
                    } else if (v == 'delete') {
                      _confirmDelete(community);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                        value: 'edit', child: Text(l10n.editCommunity)),
                    PopupMenuItem(
                        value: 'delete', child: Text(l10n.deleteCommunity)),
                  ],
                ),
            ],
          ),
          body: community == null
              ? (snap.hasError || snap.connectionState == ConnectionState.active
                  ? Center(
                      child: EmptyState(
                        icon: Icons.groups_outlined,
                        title: l10n.noCommunitiesFound,
                        hint: l10n.noCommunitiesHint,
                      ),
                    )
                  : const Center(child: CircularProgressIndicator()))
              : _buildBody(context, community),
        );
      },
    );
  }

  Future<void> _confirmDelete(CommunityModel community) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(l10n.deleteCommunity),
        content: Text(l10n.deleteCommunityBody),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.commonDelete)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await ref
          .read(communityRepositoryProvider)
          .deleteCommunity(community.id);
      if (mounted) Navigator.of(context).pop();
    });
  }

  Widget _buildBody(BuildContext context, CommunityModel c) {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    final member = c.isMember(_uid);
    final owner = c.isOwner(_uid);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: AppColors.heroGradient,
            borderRadius: BorderRadius.circular(AppRadius.xl),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.groups_rounded,
                        color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            const Icon(Icons.location_on_outlined,
                                size: 15, color: Colors.white70),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                c.areaLabel,
                                style: const TextStyle(
                                    fontSize: 13, color: Colors.white70),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (c.description.isNotEmpty) ...[
                const SizedBox(height: 14),
                TranslatableText(
                  original: c.description,
                  style: const TextStyle(
                      fontSize: 13.5, height: 1.45, color: Colors.white),
                  mutedColor: Colors.white70,
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(Icons.people_outline_rounded,
                      size: 17, color: Colors.white70),
                  const SizedBox(width: 6),
                  Text(
                    l10n.communityMembersCount(c.memberCount),
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white),
                  ),
                  if (c.ownerName.isNotEmpty) ...[
                    const SizedBox(width: 14),
                    Flexible(
                      child: Text(
                        '${l10n.communityOwner}: ${c.ownerName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, color: Colors.white70),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              if (!owner)
                SizedBox(
                  width: double.infinity,
                  child: member
                      ? OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(() => ref
                                  .read(communityRepositoryProvider)
                                  .leave(c.id, _uid)),
                          icon: const Icon(Icons.logout_rounded, size: 18),
                          label: Text(l10n.leaveCommunity),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                            minimumSize: const Size.fromHeight(46),
                          ),
                        )
                      : FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(() => ref
                                  .read(communityRepositoryProvider)
                                  .join(c.id, _uid)),
                          icon: const Icon(Icons.group_add_rounded, size: 18),
                          label: Text(l10n.joinCommunity),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.primaryDark,
                            minimumSize: const Size.fromHeight(46),
                          ),
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        _sectionHeader(
          context,
          l10n.communityAnnouncements,
          action: c.canAnnounce(_uid)
              ? TextButton.icon(
                  onPressed: () => _postAnnouncement(c),
                  icon: const Icon(Icons.campaign_outlined, size: 18),
                  label: Text(l10n.postAnnouncement),
                )
              : null,
        ),
        if (!member)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 18, color: muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(l10n.announcementsMembersOnly,
                      style: TextStyle(fontSize: 13, color: muted)),
                ),
              ],
            ),
          )
        else
          _buildAnnouncements(context, c),
        const SizedBox(height: 22),
        _sectionHeader(context, l10n.communityListings),
        _buildListings(context, c),
        const SizedBox(height: 22),
        _sectionHeader(context, l10n.communityMembersTitle),
        _buildMembers(context, c),
      ],
    );
  }

  Widget _sectionHeader(BuildContext context, String title,
      {Widget? action}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textOf(context),
            ),
          ),
        ),
        if (action != null) action,
      ],
    );
  }

  Widget _buildAnnouncements(BuildContext context, CommunityModel c) {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    return StreamBuilder<List<CommunityAnnouncement>>(
      stream: ref
          .watch(communityRepositoryProvider)
          .watchAnnouncements(c.id),
      builder: (context, snap) {
        final items = snap.data ?? const <CommunityAnnouncement>[];
        if (items.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(l10n.noAnnouncements,
                style: TextStyle(fontSize: 13, color: muted)),
          );
        }
        return Column(
          children: [
            for (final a in items)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(
                      AppColors.isDark(context) ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(
                      color: AppColors.primary.withOpacity(0.30)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.campaign_rounded,
                            size: 19, color: AppColors.primaryOf(context)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TranslatableText(
                            original: a.title,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textOf(context),
                            ),
                            mutedColor: muted,
                          ),
                        ),
                        if (a.authorId == _uid || c.canAnnounce(_uid))
                          IconButton(
                            tooltip: l10n.commonDelete,
                            icon: Icon(Icons.delete_outline_rounded,
                                size: 19, color: muted),
                            onPressed: _busy
                                ? null
                                : () => _run(() => ref
                                    .read(communityRepositoryProvider)
                                    .deleteAnnouncement(c.id, a.id)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TranslatableText(
                      original: a.body,
                      style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: AppColors.textOf(context)),
                      mutedColor: muted,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${a.authorName} · ${a.createdAt.day}.${a.createdAt.month}.${a.createdAt.year}',
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _postAnnouncement(CommunityModel c) async {
    final l10n = AppLocalizations.of(context)!;
    final title = TextEditingController();
    final body = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text(l10n.postAnnouncement),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  maxLength: 120,
                  decoration:
                      InputDecoration(labelText: l10n.announcementTitle),
                  onChanged: (_) => setLocal(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: body,
                  maxLength: 2000,
                  maxLines: 5,
                  minLines: 3,
                  decoration:
                      InputDecoration(labelText: l10n.announcementBody),
                  onChanged: (_) => setLocal(() {}),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.commonCancel)),
            FilledButton(
              onPressed: title.text.trim().isEmpty || body.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: Text(l10n.commonSend),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => ref.read(communityRepositoryProvider).postAnnouncement(
          communityId: c.id,
          authorId: _uid,
          authorName: communityActorName(),
          title: title.text,
          body: body.text,
        ));
  }

  Widget _buildListings(BuildContext context, CommunityModel c) {
    final l10n = AppLocalizations.of(context)!;
    return StreamBuilder<List<RequestModel>>(
      stream: ref.watch(requestRepositoryProvider).watchRequests(),
      builder: (context, snap) {
        final items = (snap.data ?? const <RequestModel>[])
            .where((r) => r.communityId == c.id && r.isOpen && !r.isExpired)
            .toList();
        if (items.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(l10n.noCommunityListings,
                style: TextStyle(
                    fontSize: 13, color: AppColors.mutedOf(context))),
          );
        }
        return Column(
          children: [
            for (final r in items)
              RequestCard(
                request: r,
                isOwn: r.ownerId == _uid,
                showInterestButton: r.ownerId != _uid,
                onInterest: () => showInterestFlow(
                  context,
                  ref,
                  r,
                  uid: _uid,
                  actorName: communityActorName(),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => RequestDetailScreen(request: r)),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildMembers(BuildContext context, CommunityModel c) {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    final key = c.memberIds.join(',');
    if (key != _namesKey) {
      _namesKey = key;
      _namesFuture = _memberNames(c);
    }
    return FutureBuilder<Map<String, String>>(
      future: _namesFuture,
      builder: (context, snap) {
        final names = snap.data ?? const <String, String>{};
        final ids = [
          c.ownerId,
          ...c.memberIds.where((id) => id != c.ownerId),
        ];
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceOf(context),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.borderOf(context)),
          ),
          child: Column(
            children: [
              for (var i = 0; i < ids.length; i++) ...[
                if (i > 0)
                  Divider(
                      height: 1, color: AppColors.borderOf(context)),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primary.withOpacity(
                        AppColors.isDark(context) ? 0.25 : 0.12),
                    child: Text(
                      (names[ids[i]] ?? '?').substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryOf(context),
                      ),
                    ),
                  ),
                  title: Text(
                    names[ids[i]] ?? l10n.userFallback,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textOf(context),
                    ),
                  ),
                  subtitle: c.isOwner(ids[i])
                      ? Text(l10n.communityOwner,
                          style: TextStyle(fontSize: 12, color: muted))
                      : c.isModerator(ids[i])
                          ? Text(l10n.communityModerator,
                              style: TextStyle(fontSize: 12, color: muted))
                          : null,
                  trailing: c.isOwner(_uid) && !c.isOwner(ids[i])
                      ? PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'mod') {
                              final mods = c.isModerator(ids[i])
                                  ? c.moderatorIds
                                      .where((m) => m != ids[i])
                                      .toList()
                                  : [...c.moderatorIds, ids[i]];
                              _run(() => ref
                                  .read(communityRepositoryProvider)
                                  .updateCommunity(
                                      c.copyWith(moderatorIds: mods)));
                            } else if (v == 'remove') {
                              _run(() => ref
                                  .read(communityRepositoryProvider)
                                  .removeMember(c.id, ids[i]));
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'mod',
                              child: Text(c.isModerator(ids[i])
                                  ? l10n.removeModerator
                                  : l10n.makeModerator),
                            ),
                            PopupMenuItem(
                              value: 'remove',
                              child: Text(l10n.removeMember),
                            ),
                          ],
                        )
                      : null,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
