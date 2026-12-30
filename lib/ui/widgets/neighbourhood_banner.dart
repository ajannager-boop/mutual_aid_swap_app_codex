import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';

/// Web feed introduction, with the artwork kept separate from the controls.
class NeighbourhoodBanner extends StatelessWidget {
  final String location;
  final VoidCallback ask;
  final VoidCallback offer;

  const NeighbourhoodBanner({
    super.key,
    required this.location,
    required this.ask,
    required this.offer,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return LayoutBuilder(builder: (context, bounds) {
      final wide = bounds.maxWidth >= 740;
      final inset = ((bounds.maxWidth - 1060) / 2).clamp(18.0, double.infinity);
      final width = bounds.maxWidth - inset * 2;
      Widget action(
          String label, IconData icon, bool primary, VoidCallback run) {
        return FilledButton.icon(
          onPressed: run,
          icon: width < 318
              ? null
              : Icon(icon, size: 19, color: AppColors.primaryDark),
          label:
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          style: FilledButton.styleFrom(
            foregroundColor: AppColors.primaryDark,
            backgroundColor:
                primary ? AppColors.accent : const Color(0xfff6fff9),
            minimumSize: const Size(0, 44),
            padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 13),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        );
      }

      return DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [
            Color(0xff093e37),
            Color(0xff086259),
            Color(0xff168678)
          ]),
        ),
        child: Stack(children: [
          Positioned(
            right: wide ? inset - 16 : 0,
            bottom: wide ? 0 : 69,
            child: CustomPaint(
              size: wide
                  ? Size((width * .43).clamp(270.0, 445.0), 180)
                  : Size(width * .46, 100),
              painter: const NeighbourhoodStreet(),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
                inset, wide ? 23 : 12, inset, wide ? 28 : 18),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: width * .56,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (location.isNotEmpty)
                        Row(children: [
                          const Icon(Icons.location_on_outlined,
                              color: Color(0xffffcd7b), size: 17),
                          const SizedBox(width: 4),
                          Expanded(
                              child: Text(location,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Color(0xffffdfaa),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600))),
                        ]),
                      const SizedBox(height: 6),
                      Text(t.webHeadline,
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: wide ? 34 : 24,
                              height: 1.13,
                              letterSpacing: -.65)),
                    ]),
              ),
              SizedBox(height: wide ? 22 : 16),
              SizedBox(
                  width: width,
                  child: Wrap(spacing: 10, runSpacing: 8, children: [
                    action(t.webAsk, Icons.front_hand_rounded, true, ask),
                    action(t.webOffer, Icons.volunteer_activism_rounded, false,
                        offer),
                  ])),
            ]),
          ),
        ]),
      );
    });
  }
}

/// An original canal-side streetscape drawn on a 460 by 190 grid.
class NeighbourhoodStreet extends CustomPainter {
  const NeighbourhoodStreet();
  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / 460).clamp(0.0, size.height / 190);
    canvas.translate(0, size.height - 190 * scale);
    canvas.scale(scale);
    const ink = Color(0xff103f40),
        mint = Color(0xff9ddccb),
        cream = Color(0xffffedc6),
        amber = Color(0xffffc261),
        coral = Color(0xffef865c),
        leaf = Color(0xff50b897);
    final p = Paint();
    void box(double x, double y, double w, double h, Color color,
        [double r = 0]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
          p..color = color);
    }

    void disc(double x, double y, double r, Color color) {
      canvas.drawCircle(Offset(x, y), r, p..color = color);
    }

    void line(double x, double y, double u, double v, Color color,
        [double stroke = 2]) {
      canvas.drawLine(
          Offset(x, y),
          Offset(u, v),
          p
            ..color = color
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round);
    }

    disc(319, 79, 61, const Color(0x24ffeea1));
    disc(319, 79, 49, amber);
    for (final x in [45.0, 103.0, 365.0]) {
      final y = x == 103 ? 30.0 : 54.0;
      box(x, y, 58, 5, const Color(0x66ffffff), 3);
      box(x + 11, y - 6, 32, 7, const Color(0x66ffffff), 4);
    }
    for (final o in [
      const Offset(218, 19),
      const Offset(250, 28),
      const Offset(236, 9)
    ]) {
      line(o.dx - 5, o.dy, o.dx, o.dy + 3, cream);
      line(o.dx, o.dy + 3, o.dx + 5, o.dy, cream);
    }
    for (var i = 0; i < 15; i++) {
      final h = 38.0 + i * 19 % 54;
      box(27 + i * 27.0, 170 - h, 28, h, const Color(0xff368d80), 3);
    }
    void tree(double x, double y, double r, Color c) {
      disc(x, y, r, c);
      disc(x - r * .5, y + r * .48, r * .72, c);
      disc(x + r * .51, y + r * .42, r * .7, c);
      line(x, 171, x, y - 6, ink, 3);
      line(x, y + 15, x - 10, y + 6, ink);
      line(x, y + 6, x + 8, y - 2, ink);
    }

    tree(63, 108, 25, leaf);
    tree(383, 100, 32, mint);
    void house(
        double x, double y, double w, Color facade, Color roof, bool stepped) {
      final mid = x + w / 2;
      box(x + w * .73, y - 25, 9, 24, roof);
      box(x, y, w, 171 - y, facade);
      if (stepped) {
        for (var i = 0; i < 4; i++) {
          final dx = 6.0 + i * 7;
          box(x + dx, y - (i + 1) * 8, w - 2 * dx, 9, facade);
          box(x + dx - 1, y - (i + 1) * 8, w - 2 * dx + 2, 2, roof);
        }
      } else {
        canvas.drawPath(
            Path()
              ..moveTo(x, y)
              ..lineTo(mid, y - 33)
              ..lineTo(x + w, y)
              ..close(),
            p..color = facade);
        line(x - 2, y, mid, y - 33, roof, 5);
        line(mid, y - 33, x + w + 2, y, roof, 5);
      }
      disc(mid, y - 10, 5, ink);
      disc(mid, y - 10, 2.4, cream);
      box(x, y + 1, w, 3, roof);
      for (double yy = y + 11; yy < 130; yy += 27) {
        for (int i = 0; i < 3; i++) {
          final xx = x + 9 + i * (w - 28) / 2;
          box(xx - 1, yy - 1, 13, 19, cream);
          box(xx, yy, 11, 17, ink);
          box(xx + 2, yy + 2, 7, 9, i == 1 ? amber : mint);
          line(xx, yy + 7, xx + 10, yy + 7, ink, 1);
          box(xx - 2, yy + 17, 15, 2, roof);
        }
      }
      box(x + 9, 143, 16, 28, ink, 2);
      box(x + 12, 146, 10, 9, amber);
      disc(x + 21, 161, 1.3, cream);
      box(x + w - 30, 144, 21, 17, ink);
      box(x + w - 28, 146, 17, 12, cream);
      box(x + w - 33, 141, 27, 5, roof, 1);
    }

    house(83, 96, 66, cream, coral, false);
    house(151, 65, 74, coral, ink, true);
    house(227, 87, 63, mint, ink, false);
    house(292, 99, 68, cream, coral, true);
    tree(363, 130, 21, leaf);
    tree(79, 144, 15, amber);
    tree(419, 133, 18, leaf);
    box(24, 170, 422, 5, ink, 2);
    box(30, 175, 407, 3, mint, 1);
    for (final x in [94.0, 207.0, 297.0, 343.0]) {
      box(x, 182, 32, 2, mint, 1);
      box(x + 18, 187, 39, 2, leaf, 1);
    }
    for (final x in [129.0, 156.0]) {
      disc(x, 161, 10, ink);
      disc(x, 161, 7.5, mint);
    }
    line(129, 161, 138, 150, ink);
    line(138, 150, 150, 150, ink);
    line(150, 150, 142, 161, ink);
    line(142, 161, 129, 161, ink);
    line(142, 161, 136, 145, ink);
    line(133, 145, 139, 145, ink, 3);
    line(156, 161, 148, 142, ink);
    line(148, 142, 154, 142, ink);
  }

  @override
  bool shouldRepaint(NeighbourhoodStreet oldDelegate) => false;
}
