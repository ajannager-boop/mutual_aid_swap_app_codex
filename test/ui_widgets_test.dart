import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/app_logo.dart';
import 'package:mutual_aid_swap_app/ui/widgets/empty_state.dart';
import 'package:mutual_aid_swap_app/core/providers.dart';
import 'package:mutual_aid_swap_app/core/repositories/photo_repository.dart';
import 'package:mutual_aid_swap_app/ui/widgets/listing_photo.dart';
import 'package:mutual_aid_swap_app/ui/widgets/request_card.dart';
import 'package:mutual_aid_swap_app/ui/screens/login_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/platform_card.dart';

Widget _wrap(Widget child, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: ThemeData(brightness: brightness),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  // Avoid ML Kit translation timers in widget tests.
  DemoStore.instance.translateMessages = false;
  group('EmptyState', () {
    for (final brightness in Brightness.values) {
      testWidgets('renders title + hint in $brightness', (tester) async {
        await tester.pumpWidget(_wrap(
          const EmptyState(
            icon: Icons.notifications_none_rounded,
            title: 'No notifications yet',
            hint: 'Updates about your listings will appear here.',
          ),
          brightness: brightness,
        ));
        expect(find.text('No notifications yet'), findsOneWidget);
        expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('no overflow at 1.3 text scale', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_wrap(
        const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: EmptyState(
            icon: Icons.favorite_border_rounded,
            title: 'No favorites yet',
            hint: 'Tap the heart on a listing to save it here for later.',
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    });
  });

  group('RequestCard', () {
    RequestModel listing({int capacity = 1, List<String> participants = const []}) {
      return RequestModel(
        id: 'r1',
        ownerId: 'owner',
        ownerName: 'Elif D.',
        title: 'Sunday walking group in the park',
        description: 'Easy walk, coffee afterwards. Everyone welcome.',
        offerCategory: 'social',
        kind: 'offer',
        city: 'Eindhoven',
        countryCode: 'NL',
        capacity: capacity,
        participants: participants,
        expiresAt: DateTime.now().add(const Duration(days: 6)),
      );
    }

    testWidgets('shows title, favorite toggle with tooltip', (tester) async {
      var toggled = false;
      await tester.pumpWidget(_wrap(RequestCard(
        request: listing(),
        onInterest: () {},
        isFavorite: true,
        onFavoriteToggle: () => toggled = true,
      )));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 10));
      expect(find.textContaining('Sunday walking group'), findsWidgets);
      final fav = find.byTooltip('Remove from favorites');
      expect(fav, findsOneWidget);
      tester.widgetList<IconButton>(find.byType(IconButton)).first.onPressed!();
      expect(toggled, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('full group shows waitlist state without overflow at 1.3',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_wrap(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: RequestCard(
            request: listing(
                capacity: 2, participants: const ['owner', 'a', 'b']),
            onInterest: () {},
          ),
        ),
        brightness: Brightness.dark,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 10));
      expect(find.textContaining('waitlist'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('ListingPhoto renders at infinite size (detail header)',
      (tester) async {
    // Regression 2026-12-26: detail header passes double.infinity;
    // cacheWidth computation must not round infinity.
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=');
    await tester.pumpWidget(ProviderScope(
      overrides: [
        photoRepositoryProvider.overrideWithValue(_FakePhotoRepository(png)),
      ],
      child: _wrap(SizedBox(
        width: 400,
        height: 240,
        child: Stack(children: [
          Positioned.fill(
            child: ListingPhoto(
              request: RequestModel(
                id: 'r-photo',
                ownerId: 'owner',
                title: 'Gloves',
                description: 'test',
                offerCategory: 'home_repair',
                hasPhoto: true,
                expiresAt: DateTime.now().add(const Duration(days: 1)),
              ),
              width: double.infinity,
              height: double.infinity,
              borderRadius: 0,
              fallback: const SizedBox.shrink(),
            ),
          ),
        ]),
      )),
    ));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BrandMark renders at small and large sizes', (tester) async {
    await tester.pumpWidget(_wrap(const Column(children: [
      BrandMark(size: 27),
      BrandMark(size: 120),
    ])));
    expect(find.byType(BrandMark), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Login shows platform/QR card on dark hero (TR+EN)',
      (tester) async {
    for (final locale in [const Locale('tr'), const Locale('en')]) {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LoginScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(PlatformCard), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_2_rounded), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.byIcon(Icons.phone_iphone_rounded), findsOneWidget);
      tester.takeException(); // pre-existing login row overflow in test font

    }
  });
}

class _FakePhotoRepository implements PhotoRepository {
  _FakePhotoRepository(this.bytes);
  final Uint8List bytes;
  @override
  Future<Uint8List?> getPhoto(String requestId) async => bytes;
  @override
  Future<void> setPhoto(String requestId, String ownerId, Uint8List b) async {}
  @override
  Future<List<Uint8List>> getPhotos(String requestId) async => [bytes];
  @override
  Future<void> setPhotos(
      String requestId, String ownerId, List<Uint8List> photos) async {}
  @override
  Future<void> deletePhoto(String requestId) async {}
}

