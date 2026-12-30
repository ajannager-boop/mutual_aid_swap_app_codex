import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'category_art.dart';
import 'elver_feed.dart';
import 'neighbourhood_banner.dart';

class ProfileCover extends StatelessWidget {
  final String name, location, email;
  final bool verified;
  final VoidCallback onEdit;

  const ProfileCover(
      {super.key,
      required this.name,
      required this.location,
      required this.email,
      required this.verified,
      required this.onEdit});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 660;
      final size = wide ? 80.0 : 56.0;
      return ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: AppColors.heroGradient),
          child: Stack(children: [
            Positioned(
                right: wide ? 18 : 0,
                bottom: 0,
                child: CustomPaint(
                    size:
                        Size(wide ? 316 : box.maxWidth * .43, wide ? 136 : 74),
                    painter: const NeighbourhoodStreet())),
            Padding(
              padding: EdgeInsets.all(wide ? 28 : 18),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                          width: size,
                          height: size,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xffffd795),
                              border:
                                  Border.all(color: Colors.white, width: 3)),
                          child: Text(
                              name.isEmpty
                                  ? 'E'
                                  : name.characters.first.toUpperCase(),
                              style: TextStyle(
                                  color: AppColors.primaryDark,
                                  fontSize: size * .45,
                                  fontWeight: FontWeight.w800))),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Padding(
                              padding: EdgeInsets.only(right: wide ? 302 : 0),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(name,
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontSize: wide ? 26 : 21,
                                            fontWeight: FontWeight.w800,
                                            height: 1.15)),
                                    if (location.isNotEmpty)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 6),
                                          child: Row(children: [
                                            const Icon(
                                                Icons.location_on_outlined,
                                                size: 16,
                                                color: Color(0xffffcc83)),
                                            const SizedBox(width: 4),
                                            Flexible(
                                                child: Text(location,
                                                    style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 14)))
                                          ])),
                                    if (email.isNotEmpty)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 4),
                                          child: Text(email,
                                              style: const TextStyle(
                                                  color: Color(0xffdbefe9),
                                                  fontSize: 13))),
                                    if (verified)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 5),
                                          child: Row(children: [
                                            const Icon(Icons.verified_rounded,
                                                size: 16,
                                                color: Color(0xff9bf0d1)),
                                            const SizedBox(width: 4),
                                            Flexible(
                                                child: Text(t.verifiedBadge,
                                                    style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 12)))
                                          ])),
                                  ]))),
                    ]),
                    const SizedBox(height: 18),
                    ConstrainedBox(
                        constraints: BoxConstraints(
                            maxWidth: wide ? 260 : box.maxWidth * .54),
                        child: FilledButton.icon(
                            onPressed: onEdit,
                            icon: const Icon(Icons.edit_rounded, size: 17),
                            label: Text(t.editProfile),
                            style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                backgroundColor: AppColors.accent,
                                foregroundColor: AppColors.primaryDark))),
                  ]),
            ),
          ]),
        ),
      );
    });
  }
}

class ConnectionsCover extends StatelessWidget {
  const ConnectionsCover({super.key});
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return LayoutBuilder(builder: (context, box) {
      final inset = ((box.maxWidth - 840) / 2).clamp(18.0, double.infinity);
      final compact =
          box.maxWidth < 500 || MediaQuery.sizeOf(context).height < 520;
      return Container(
        padding: EdgeInsets.symmetric(
            horizontal: inset, vertical: compact ? 16 : 24),
        color: feedSurface(context),
        child: Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(t.navConnections,
                    style: TextStyle(
                        color: feedForeground(context),
                        letterSpacing: -.8,
                        fontSize: compact ? 28 : 34,
                        fontWeight: FontWeight.w800)),
                if (MediaQuery.sizeOf(context).height >= 520) ...[
                  const SizedBox(height: 4),
                  Text(t.connectionsSubtitle,
                      style: TextStyle(
                          color: AppColors.mutedOf(context),
                          fontSize: 14,
                          height: 1.3)),
                ],
              ])),
          const SizedBox(width: 12),
          CategoryArt('social', size: compact ? 64 : 82),
        ]),
      );
    });
  }
}
