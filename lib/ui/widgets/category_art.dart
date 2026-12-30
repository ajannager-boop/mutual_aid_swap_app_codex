import 'package:flutter/material.dart';
import '../../core/categories.dart';
import 'category_style.dart';

/// Explicit coordinates keep the art independent of taxonomy sort order.
class CategoryArt extends StatelessWidget {
  final String category;
  final double size;
  const CategoryArt(this.category, {super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    final cell = switch (categoryCode(category)) {
      'home_repair' => 0,
      'cleaning' => 1,
      'food' => 2,
      'care' => 3,
      'education' => 4,
      'tech' => 5,
      'transport' => 6,
      'vehicle' => 7,
      'official' => 8,
      'crafts' => 9,
      'social' => 10,
      _ => 11,
    };
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * .22),
        child: ColoredBox(
          color: const Color(0xfffff5e2),
          child: OverflowBox(
            alignment: Alignment((cell % 4) * 2 / 3 - 1, (cell ~/ 4) - 1.0),
            minWidth: size * 4,
            maxWidth: size * 4,
            minHeight: size * 3,
            maxHeight: size * 3,
            child: Image.asset(
              'assets/illustrations/categories.png',
              excludeFromSemantics: true,
              fit: BoxFit.fill,
              errorBuilder: (_, __, ___) => Align(
                  alignment:
                      Alignment((cell % 4) * 2 / 3 - 1, (cell ~/ 4) - 1.0),
                  child: SizedBox.square(
                      dimension: size,
                      child: Icon(categoryStyle(category).icon,
                          size: size * .5, color: const Color(0xff094b42)))),
            ),
          ),
        ),
      ),
    );
  }
}
