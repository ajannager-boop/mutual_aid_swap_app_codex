import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/map_view.dart';

void main() {
  testWidgets(
      'compass always visible, highlighted when rotated, tap resets north',
      (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ListingMap(
            requests: [],
            onTapRequest: _noop,
            centerLat: 51.44,
            centerLng: 5.48,
            centerLabel: 'Eindhoven',
          ),
        ),
      ),
    );
    await tester.pump();
    // Compass + rotation lock are always visible (dimmed at north).
    expect(find.byIcon(Icons.navigation_rounded), findsOneWidget);
    expect(find.byIcon(Icons.lock_open_rounded), findsOneWidget);
    final dimmed = tester.widget<Opacity>(find.ancestor(
        of: find.byIcon(Icons.navigation_rounded),
        matching: find.byType(Opacity)));
    expect(dimmed.opacity, lessThan(1));

    // Two-finger rotate gesture around the map centre.
    const center = Offset(400, 300);
    final g1 = await tester.startGesture(center + const Offset(-80, 0));
    final g2 = await tester.startGesture(center + const Offset(80, 0));
    for (var i = 1; i <= 10; i++) {
      final t = i / 10;
      // Rotate both pointers by up to ~50 degrees.
      final a = t * 0.9;
      final dx = 80 * (1 - a * a / 2);
      final dy = 80 * a;
      await g1.moveTo(center + Offset(-dx, -dy));
      await g2.moveTo(center + Offset(dx, dy));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g1.up();
    await g2.up();
    await tester.pump();

    expect(find.byIcon(Icons.navigation_rounded), findsOneWidget,
        reason: 'compass/reset button should appear after rotation');

    await tester.tap(find.byIcon(Icons.navigation_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.navigation_rounded), findsOneWidget,
        reason: 'compass stays visible (dimmed) at north');
    final after = tester.widget<Opacity>(find.ancestor(
        of: find.byIcon(Icons.navigation_rounded),
        matching: find.byType(Opacity)));
    expect(after.opacity, lessThan(1), reason: 'dimmed again at north');
  });
  testWidgets('rotation lock prevents rotate gesture, unlock restores',
      (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ListingMap(
            requests: [],
            onTapRequest: _noop,
            centerLat: 51.44,
            centerLng: 5.48,
            centerLabel: 'Eindhoven',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.lock_open_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);

    Future<void> rotateGesture() async {
      const center = Offset(400, 300);
      final g1 = await tester.startGesture(center + const Offset(-80, 0));
      final g2 = await tester.startGesture(center + const Offset(80, 0));
      for (var i = 1; i <= 10; i++) {
        final t = i / 10;
        final a = t * 0.9;
        final dx = 80 * (1 - a * a / 2);
        final dy = 80 * a;
        await g1.moveTo(center + Offset(-dx, -dy));
        await g2.moveTo(center + Offset(dx, dy));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g1.up();
      await g2.up();
      await tester.pump();
    }

    bool compassDimmed() {
      // Highlighted compass has no Opacity wrapper at all.
      final finder = find.ancestor(
          of: find.byIcon(Icons.navigation_rounded),
          matching: find.byType(Opacity));
      if (finder.evaluate().isEmpty) return false;
      return tester.widget<Opacity>(finder).opacity < 1;
    }

    await rotateGesture();
    expect(compassDimmed(), isTrue,
        reason: 'locked map must stay north-up under rotate gesture');

    await tester.tap(find.byIcon(Icons.lock_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.lock_open_rounded), findsOneWidget);
    await rotateGesture();
    expect(compassDimmed(), isFalse,
        reason: 'unlocked map rotates again (compass highlighted)');
  });
}

void _noop(dynamic _) {}
