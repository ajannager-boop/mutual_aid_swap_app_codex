import '../../core/live_pages.dart';
import '../widgets/page_footer.dart';
import '../widgets/section_page.dart';
import '../widgets/elver_feed.dart';
import '../widgets/category_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/demo/demo_store.dart';
import '../../core/local_groups.dart';
import '../../core/models/community_model.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/empty_state.dart';
import '../widgets/community_unread_badge.dart';
import '../widgets/error_state.dart';
import '../widgets/live_name.dart';
import 'community_detail_screen.dart';

/// Signed-in uid (or the demo uid) for community actions.
String communityUid() =>
    DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();

String communityActorName() => DemoStore.instance.demoMode
    ? DemoStore.instance.profileName
    : (currentFirebaseUser()?.displayName ?? '');

/// Community discovery: my communities first, then the rest, with
/// search over name / approximate area and a create action.
class CommunitiesScreen extends ConsumerStatefulWidget {
  final String city;
  final bool localOnly;
  const CommunitiesScreen({super.key, this.city = '', this.localOnly = false});

  @override
  ConsumerState<CommunitiesScreen> createState() => _CommunitiesScreenState();
}

class _CommunitiesScreenState extends ConsumerState<CommunitiesScreen> {
  String _query = '';
  int _filter = 0;
  bool _openOnly = false;
  late bool _localOnly = widget.localOnly && widget.city.trim().isNotEmpty;
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final uid = communityUid();
    final discovery = ref.watch(discoveryGroupsProvider);
    final results = _filter == 1
        ? ref.watch(joinedGroupsProvider(uid)).whenData(
            (rows) => LoadedRows<CommunityModel>(rows, complete: true))
        : discovery;
    return Scaffold(
      backgroundColor: feedSurface(context),
      appBar: sectionBar(context, l10n.communitiesTitle),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showCommunityForm(context, ref),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(l10n.createCommunity),
      ),
      body: results.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => ErrorState(onRetry: () {
          if (_filter == 1) {
            ref.invalidate(joinedGroupsProvider(uid));
          } else {
            ref.invalidate(discoveryGroupsProvider);
          }
        }),
        data: (page) {
          final list = page.rows;
          final filtered =
              _openOnly || _localOnly || _filter != 0 || _query.isNotEmpty;
          final groups = sortCommunitiesForDiscovery(
              list
                  .where((c) =>
                      (c.isMember(uid) ||
                          !DemoStore.instance.isBlocked(c.ownerId)) &&
                      (!_openOnly || !c.isApproval) &&
                      (!_localOnly || inCommunityArea(c, widget.city)) &&
                      (_filter == 0 || c.isMember(uid) == (_filter == 1)) &&
                      communityMatchesQuery(c, _query))
                  .toList(),
              uid);
          return ListView.builder(
            padding: sectionInsets(context, bottom: 108),
            itemCount: groups.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionIntro(
                          l10n.neighbourTitle, l10n.neighbourHint, 'social'),
                      const SizedBox(height: 14),
                      TextField(
                        key: const ValueKey('community-search'),
                        controller: _search,
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: l10n.communitySearchHint,
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close),
                                  tooltip: MaterialLocalizations.of(context)
                                      .deleteButtonTooltip,
                                  onPressed: () {
                                    _search.clear();
                                    setState(() => _query = '');
                                  }),
                          filled: true,
                          fillColor: AppColors.surfaceOf(context),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(28),
                              borderSide: BorderSide(
                                  color: AppColors.borderOf(context))),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SectionFilters([
                        l10n.categoryAll,
                        l10n.joinedGroups,
                        l10n.exploreGroups
                      ], _filter, (i) => setState(() => _filter = i)),
                      Wrap(spacing: 8, children: [
                        if (widget.city.trim().isNotEmpty)
                          FilterChip(
                              key: const ValueKey('community-local'),
                              avatar:
                                  const Icon(Icons.place_outlined, size: 17),
                              label: Text(widget.city.trim()),
                              selected: _localOnly,
                              onSelected: (v) =>
                                  setState(() => _localOnly = v)),
                        FilterChip(
                            key: const ValueKey('community-open'),
                            avatar:
                                const Icon(Icons.lock_open_rounded, size: 17),
                            label: Text(l10n.groupOpen),
                            selected: _openOnly,
                            onSelected: (v) => setState(() => _openOnly = v)),
                      ]),
                      const SizedBox(height: 10),
                      if (groups.isEmpty && page.complete)
                        EmptyState(
                            icon: Icons.groups_outlined,
                            title: l10n.noCommunitiesFound,
                            hint: l10n.noCommunitiesHint,
                            actionLabel: filtered ? l10n.groupReset : null,
                            onAction: filtered
                                ? () => setState(() {
                                      _search.clear();
                                      _query = '';
                                      _filter = 0;
                                      _openOnly = false;
                                      _localOnly = false;
                                    })
                                : null),
                    ]);
              }
              if (index <= groups.length) {
                final c = groups[index - 1];
                return KeyedSubtree(
                    key: ValueKey(c.id),
                    child: _communityCard(context, c, uid));
              }
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageFooter(page, l10n.moreGroups),
                    if (_query.isEmpty &&
                        _filter != 1 &&
                        !_openOnly &&
                        widget.city.trim().toLowerCase() == 'eindhoven')
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 8),
                        leading: const Icon(Icons.add_home_work_outlined),
                        title: Text(l10n.pilotTemplateTitle,
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(l10n.pilotTemplateHint),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showCommunityForm(context, ref,
                            pilotTemplate: true),
                      ),
                  ]);
            },
          );
        },
      ),
    );
  }

  Widget _meta(IconData icon, String label, Color color) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Flexible(
            child: Text(label,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: color))),
      ]);

  Widget _communityCard(BuildContext context, CommunityModel c, String uid) {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    final joined = c.isMember(uid);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.borderOf(context)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CommunityDetailScreen(communityId: c.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CategoryArt(
                      c.id == 'demo-community-bikes'
                          ? 'vehicle'
                          : c.id == 'demo-community-strijp'
                              ? 'home_repair'
                              : 'social',
                      size: 58),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.name,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textOf(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(Icons.location_on_outlined,
                                size: 14, color: muted),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                c.areaLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, color: muted),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (joined)
                    Tooltip(
                        message: l10n.communityJoined,
                        child: Icon(Icons.check_circle_rounded,
                            color: AppColors.primaryOf(context))),
                ],
              ),
              if (c.description.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  c.description,
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, height: 1.4, color: muted),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  _meta(Icons.people_outline_rounded,
                      l10n.communityMembersCount(c.memberCount), muted),
                  if (c.isApproval)
                    _meta(Icons.how_to_reg_rounded, l10n.approvalBadge, muted)
                  else
                    _meta(Icons.lock_open_rounded, l10n.groupOpen, muted),
                  if (joined) CommunityUnreadBadge(communityId: c.id, uid: uid),
                  LiveName(
                      uid: c.ownerId,
                      fallback: c.ownerName,
                      builder: (name) => name.isEmpty
                          ? const SizedBox.shrink()
                          : _meta(Icons.person_outline_rounded, name, muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Create (or owner-edit) a community: name, approximate area label,
/// description. No exact address, no coordinates.
Future<bool?> showCommunityForm(BuildContext context, WidgetRef ref,
    {CommunityModel? existing, bool pilotTemplate = false}) {
  return showDialog<bool>(
    context: context,
    builder: (_) =>
        _CommunityFormDialog(existing: existing, pilotTemplate: pilotTemplate),
  );
}

class _CommunityFormDialog extends ConsumerStatefulWidget {
  final CommunityModel? existing;

  /// Eindhoven neighbourhood pilot starter: prefilled name/area/
  /// description and approval-only joining.
  final bool pilotTemplate;
  const _CommunityFormDialog({this.existing, this.pilotTemplate = false});

  @override
  ConsumerState<_CommunityFormDialog> createState() =>
      _CommunityFormDialogState();
}

class _CommunityFormDialogState extends ConsumerState<_CommunityFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _area;
  late final TextEditingController _description;
  bool _busy = false;
  bool _submitted = false;
  String _joinMode = 'approval';

  @override
  void initState() {
    super.initState();
    // New communities default to approval-only joining; the
    // owner can switch to open explicitly in the form.
    _joinMode = widget.existing?.joinMode ?? 'approval';
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _area = TextEditingController(text: widget.existing?.areaLabel ?? '');
    _description =
        TextEditingController(text: widget.existing?.description ?? '');
  }

  bool _templateApplied = false;

  void _applyTemplate(AppLocalizations l10n) {
    if (_templateApplied || !widget.pilotTemplate) return;
    _templateApplied = true;
    if (_name.text.isEmpty) _name.text = l10n.pilotTemplateName;
    if (_area.text.isEmpty) _area.text = l10n.pilotTemplateArea;
    if (_description.text.isEmpty) {
      _description.text = l10n.pilotTemplateDescription;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _area.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _submitted = true);
    if (_name.text.trim().isEmpty || _area.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(communityRepositoryProvider);
      final existing = widget.existing;
      if (existing != null) {
        await repo.updateCommunity(existing.copyWith(
          name: _name.text.trim(),
          areaLabel: _area.text.trim(),
          description: _description.text.trim(),
          joinMode: _joinMode,
        ));
      } else {
        await repo.createCommunity(
          ownerId: communityUid(),
          ownerName: communityActorName(),
          name: _name.text,
          areaLabel: _area.text,
          description: _description.text,
          joinMode: _joinMode,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.communitySaveFailed)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    _applyTemplate(l10n);
    final isEdit = widget.existing != null;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(isEdit ? l10n.editCommunity : l10n.createCommunity),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: l10n.communityName,
                hintText: l10n.communityNameHint,
                errorText: _submitted && _name.text.trim().isEmpty
                    ? l10n.communityNameRequired
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _area,
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: l10n.communityArea,
                hintText: l10n.communityAreaHint,
                helperMaxLines: 2,
                errorText: _submitted && _area.text.trim().isEmpty
                    ? l10n.communityAreaRequired
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(l10n.joinModeLabel,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textOf(context))),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: Text(l10n.joinModeOpen),
                  selected: _joinMode == 'open',
                  onSelected: (_) => setState(() => _joinMode = 'open'),
                ),
                ChoiceChip(
                  label: Text(l10n.joinModeApproval),
                  selected: _joinMode == 'approval',
                  onSelected: (_) => setState(() => _joinMode = 'approval'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(l10n.joinModeHint,
                style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.mutedOf(context))),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              maxLength: 1000,
              maxLines: 4,
              minLines: 2,
              decoration: InputDecoration(
                labelText: l10n.communityDescription,
                hintText: l10n.communityDescriptionHint,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : Text(isEdit ? l10n.commonSave : l10n.create),
        ),
      ],
    );
  }
}
