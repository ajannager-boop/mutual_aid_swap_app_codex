import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'category_art.dart';
import 'category_style.dart';
import 'elver_feed.dart';

class FeedInterests extends StatefulWidget {
  final Set<String> initial;
  final bool weekly;
  const FeedInterests({super.key, required this.initial, this.weekly = false});
  @override
  State<FeedInterests> createState() => _FeedInterestsState();
}

class _FeedInterestsState extends State<FeedInterests> {
  late final selected = {...widget.initial};
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
        constraints: const BoxConstraints(maxWidth: 620),
        backgroundColor: feedSurface(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(
                    child: Text(t.feedInterestTitle,
                        style: TextStyle(
                            color: ink,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            height: 1.15))),
                IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: t.commonClose,
                    icon: const Icon(Icons.close_rounded)),
              ]),
              Flexible(
                  child: SingleChildScrollView(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                    Text(widget.weekly ? t.weekChoose : t.feedInterestBody,
                        style: TextStyle(color: ink, height: 1.4)),
                    const SizedBox(height: 14),
                    LayoutBuilder(builder: (context, c) {
                      final columns = c.maxWidth >= 510
                          ? 3
                          : c.maxWidth >= 300
                              ? 2
                              : 1;
                      return Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final key in kCategories)
                          SizedBox(
                              width: (c.maxWidth - 8 * (columns - 1)) / columns,
                              child: Semantics(
                                  selected: selected.contains(key),
                                  button: true,
                                  child: Material(
                                      color: selected.contains(key)
                                          ? const Color(0xff105b49)
                                          : AppColors.surfaceOf(context),
                                      clipBehavior: Clip.antiAlias,
                                      borderRadius: BorderRadius.circular(16),
                                      child: InkWell(
                                          onTap: () => setState(() {
                                                if (!selected.add(key)) {
                                                  selected.remove(key);
                                                }
                                              }),
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 10),
                                              child: Row(children: [
                                                CategoryArt(key, size: 35),
                                                const SizedBox(width: 7),
                                                Expanded(
                                                    child: Text(
                                                        localizedCategory(
                                                            context, key),
                                                        style: TextStyle(
                                                            color: selected
                                                                    .contains(
                                                                        key)
                                                                ? Colors.white
                                                                : ink,
                                                            fontSize: 13,
                                                            height: 1.15,
                                                            fontWeight:
                                                                FontWeight
                                                                    .w700))),
                                                if (selected.contains(key))
                                                  const Icon(
                                                      Icons.check_rounded,
                                                      color: Colors.white,
                                                      size: 16)
                                              ])))))),
                      ]);
                    }),
                    const SizedBox(height: 12),
                    Text(t.feedInterestStorage,
                        style: TextStyle(
                            fontSize: 13, color: AppColors.mutedOf(context))),
                  ]))),
              const SizedBox(height: 14),
              SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xff105b49),
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(48)),
                      onPressed: () => Navigator.pop(context, selected),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 19),
                      label: Text(widget.weekly
                          ? t.commonSave
                          : '${t.feedPersonal} · ${t.commonSave}'))),
            ])));
  }
}
