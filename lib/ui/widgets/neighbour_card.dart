import 'package:flutter/material.dart';
import '../../core/taxonomy.dart';
import '../../l10n/app_localizations.dart';
import 'category_style.dart';
import 'elver_feed.dart';
import 'neighbourhood_banner.dart';

/// Deliberately excludes account email, address and coordinates.
class NeighbourCard extends StatelessWidget {
  final String name, city, bio;
  final Iterable<String> languages, skills;
  final bool demo, verified;
  const NeighbourCard(
      {super.key,
      required this.name,
      required this.city,
      required this.bio,
      required this.languages,
      required this.skills,
      required this.demo,
      this.verified = false});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    const names = {
      'en': 'English',
      'tr': 'Türkçe',
      'de': 'Deutsch',
      'nl': 'Nederlands'
    };
    final display = name.trim().isEmpty ? t.userFallback : name.trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
              color: const Color(0xffffefda),
              borderRadius: BorderRadius.circular(26)),
          child: Column(children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 0),
                child: Row(children: [
                  CircleAvatar(
                      radius: 28,
                      backgroundColor: feedInk,
                      child: Text(display.characters.first.toUpperCase(),
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 25))),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        if (demo)
                          Text(t.demoNeighbour,
                              style: const TextStyle(
                                  color: Color(0xff973d07),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13)),
                        Row(children: [
                          Flexible(
                              child: Text(display,
                                  style: const TextStyle(
                                      color: feedInk,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w900,
                                      height: 1.2))),
                          if (verified && !demo)
                            Tooltip(
                                message: t.verifiedBadge,
                                child: const Icon(Icons.verified_rounded,
                                    color: feedInk, size: 19))
                        ]),
                        if (city.isNotEmpty)
                          Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(children: [
                                const Icon(Icons.location_on_outlined,
                                    size: 16, color: feedInk),
                                Expanded(
                                    child: Text(city,
                                        style: const TextStyle(color: feedInk)))
                              ]))
                      ]))
                ])),
            if (bio.trim().isNotEmpty)
              Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(bio.trim(),
                          style: const TextStyle(
                              color: feedInk, fontSize: 15, height: 1.45)))),
            const SizedBox(
                height: 92,
                width: double.infinity,
                child: CustomPaint(painter: NeighbourhoodStreet()))
          ])),
      for (final group in [
        (t.languagesLabel, languages, true),
        (t.skillsLabel, skills, false)
      ])
        if (group.$2.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(group.$1,
              style: TextStyle(
                  color: feedForeground(context),
                  fontSize: 16,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final code in group.$2)
              Chip(
                  avatar: Icon(
                      group.$3
                          ? Icons.translate_rounded
                          : categoryStyle(kSkillCategory[code] ?? code).icon,
                      size: 16),
                  label: Text(
                      group.$3
                          ? names[code] ?? code
                          : localizedSkill(context, code),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis))
          ])
        ]
    ]);
  }
}
