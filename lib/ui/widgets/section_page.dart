import 'package:flutter/material.dart';
import 'elver_feed.dart';
import 'category_art.dart';

EdgeInsets sectionInsets(BuildContext context, {double bottom = 40}) {
  final side = ((MediaQuery.sizeOf(context).width - 740) / 2)
      .clamp(16.0, double.infinity);
  return EdgeInsets.fromLTRB(side, 12, side, bottom);
}

AppBar sectionBar(BuildContext context, String title,
        {List<Widget>? actions}) =>
    AppBar(
      backgroundColor: feedSurface(context),
      foregroundColor: feedForeground(context),
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleSpacing: 0,
      title: Text(title,
          style: TextStyle(
              color: feedForeground(context),
              fontWeight: FontWeight.w800,
              fontSize: 21)),
      actions: actions,
    );

class SectionIntro extends StatelessWidget {
  final String title, body, art;
  const SectionIntro(this.title, this.body, this.art, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: const Color(0xffffefda),
            borderRadius: BorderRadius.circular(24)),
        child: Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 22,
                        height: 1.12,
                        fontWeight: FontWeight.w900,
                        color: feedInk)),
                const SizedBox(height: 7),
                Text(body,
                    style: const TextStyle(
                        fontSize: 14, height: 1.35, color: Color(0xff34564b))),
              ])),
          const SizedBox(width: 12),
          CategoryArt(art,
              size: MediaQuery.sizeOf(context).width < 370 ? 66 : 88),
        ]),
      );
}

class SectionFilters extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  const SectionFilters(this.labels, this.selected, this.onSelect, {super.key});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, children: [
        for (var i = 0; i < labels.length; i++)
          ChoiceChip(
            selected: i == selected,
            showCheckmark: false,
            side: BorderSide.none,
            shape: const StadiumBorder(),
            selectedColor: const Color(0xff105b49),
            backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xff263e36)
                : const Color(0xffebe9dc),
            label: Text(labels[i],
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selected == i
                        ? Colors.white
                        : feedForeground(context))),
            onSelected: (_) => onSelect(i),
          ),
      ]);
}
