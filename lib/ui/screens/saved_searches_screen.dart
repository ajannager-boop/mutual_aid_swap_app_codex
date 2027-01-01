import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/demo/demo_store.dart';
import '../../core/providers.dart';
import '../../core/saved_search.dart';
import 'arrival_screen.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_style.dart';
import '../widgets/empty_state.dart';

import '../widgets/elver_feed.dart';
import '../widgets/section_page.dart';
import '../widgets/error_state.dart';
import '../widgets/category_art.dart';

class SavedSearchesScreen extends ConsumerStatefulWidget {
  const SavedSearchesScreen({super.key});
  @override
  ConsumerState<SavedSearchesScreen> createState() => _SavedSearchesState();
}

class _SavedSearchesState extends ConsumerState<SavedSearchesScreen> {
  String get _uid =>
      DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();
  late final uid = _uid;
  Stream<List<SavedSearch>> _watch() =>
      ref.read(personalRepositoryProvider).watchSavedSearches(uid);
  late Stream<List<SavedSearch>> stream = _watch();
  final removing = <String>{};

  Future<void> _remove(SavedSearch search, String label) async {
    final t = AppLocalizations.of(context)!;
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                scrollable: true,
                title: Text(t.searchRemoveTitle),
                content: Text('$label\n\n${t.searchRemoveNote}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(t.commonCancel)),
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(ctx).colorScheme.error,
                          foregroundColor: Theme.of(ctx).colorScheme.onError),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(t.commonDelete)),
                ]));
    if (!mounted ||
        uid != _uid ||
        confirm != true ||
        removing.contains(search.id)) {
      return;
    }
    setState(() => removing.add(search.id));
    String message = t.savedSearchDeleted;
    try {
      await ref
          .read(personalRepositoryProvider)
          .deleteSavedSearch(uid, search.id);
    } catch (_) {
      message = t.actionFailedRetry;
    }
    if (!mounted) return;
    setState(() => removing.remove(search.id));
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return Scaffold(
        backgroundColor: feedSurface(context),
        appBar: sectionBar(context, t.savedSearches),
        body: StreamBuilder<List<SavedSearch>>(
            stream: stream,
            builder: (ctx, snap) {
              if (uid != _uid) return const SizedBox.shrink();
              if (snap.hasError) {
                return SingleChildScrollView(
                    child: ErrorState(
                        onRetry: () => setState(() => stream = _watch())));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final searches = [...snap.data!]
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
              return ListView(padding: sectionInsets(context), children: [
                if (searches.isEmpty)
                  EmptyState(
                      icon: Icons.bookmark_border_rounded,
                      title: t.savedSearchEmpty,
                      hint: t.savedSearchEmptyHint,
                      actionLabel: t.browseListings,
                      onAction: () => Navigator.pop(context))
                else ...[
                  SectionIntro(
                      t.searchWatch, t.savedSearchAlertsHint, 'official'),
                  const SizedBox(height: 18),
                  for (final search in searches) _item(search, t),
                ]
              ]);
            }));
  }

  Widget _item(SavedSearch s, AppLocalizations t) {
    final topic = s.localTopic;
    final parts = [
      if (topic != null) topic.label(t),
      if (s.local) [s.city, s.country].where((v) => v.isNotEmpty).join(' · '),
      if (s.query.trim().isNotEmpty) '“${s.query.trim()}”',
      if (s.category != 'all') localizedCategory(context, s.category),
      if (s.kind == 'request') t.filterRequests,
      if (s.kind == 'offer') t.filterOffers,
      if (s.radiusKm != null) '${s.radiusKm} km',
    ];
    final title = parts.isEmpty ? t.savedSearches : parts.first;
    final busy = removing.contains(s.id);
    return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
            color: AppColors.surfaceOf(context),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: AppColors.borderOf(context))),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: busy
                    ? null
                    : () {
                        if (!s.local) return Navigator.pop(context, s);
                        if (topic != null) {
                          Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => ArrivalScreen(
                                  city: s.city,
                                  country: s.country,
                                  initialTopic: topic)));
                        }
                      },
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(13, 16, 6, 16),
                    child: Row(children: [
                      if (topic != null)
                        CategoryArt(topic.art, size: 48)
                      else if (s.category != 'all')
                        CategoryArt(s.category, size: 48)
                      else
                        const CircleAvatar(
                            radius: 23,
                            backgroundColor: Color(0xffdbefe5),
                            child:
                                Icon(Icons.bookmark_rounded, color: feedInk)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(title,
                                style: TextStyle(
                                    color: feedForeground(context),
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    height: 1.2)),
                            if (parts.length > 1)
                              Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Text(parts.skip(1).join(' · '),
                                      style: TextStyle(
                                          color: AppColors.mutedOf(context),
                                          fontSize: 13))),
                            const SizedBox(height: 9),
                            Row(children: [
                              Flexible(
                                  child: Text(t.searchApply,
                                      style: TextStyle(
                                          color: AppColors.primaryOf(context),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700))),
                              const SizedBox(width: 5),
                              Icon(Icons.arrow_forward_rounded,
                                  size: 16,
                                  color: AppColors.primaryOf(context)),
                            ])
                          ])),
                      IconButton(
                          tooltip: t.commonDelete,
                          onPressed:
                              busy ? null : () => _remove(s, parts.join(' · ')),
                          icon: busy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2))
                              : Icon(Icons.delete_outline_rounded,
                                  color: AppColors.mutedOf(context))),
                    ])))));
  }
}
