import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/providers.dart';
import 'package:mutual_aid_swap_app/core/repositories/demo_repositories.dart';
import 'package:mutual_aid_swap_app/core/repositories/notification_repository.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/interest_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Listings extends DemoRequestRepository {
  RequestModel? current;
  @override
  Future<RequestModel?> getRequest(String id) async => current;
}

class _Applications extends DemoApplicationRepository {
  final sent = <(String, bool)>[];
  bool fail = false, duplicate = false;
  Completer<bool>? delay;
  @override
  Future<bool> apply(
      {required String requestId,
      required String ownerId,
      required String applicantId,
      bool waitlist = false,
      String intro = ''}) async {
    sent.add((intro, waitlist));
    if (fail) throw StateError('offline');
    return delay == null ? !duplicate : await delay!.future;
  }
}

class _Notices implements NotificationRepository {
  int attempts = 0;
  @override
  Future<void> notify(
      {required String recipientId,
      required String type,
      required String actorId,
      String actorName = '',
      String listingId = '',
      String listingTitle = '',
      String applicationId = '',
      int stars = 0,
      String? dedupeKey}) async {
    attempts++;
    throw StateError('notification unavailable');
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  final listing = RequestModel(
      id: 'sample',
      ownerId: 'owner',
      ownerName: 'Lotte',
      city: 'Eindhoven',
      title: 'Help with groceries',
      description: 'Saturday',
      offerCategory: 'food',
      expiresAt: DateTime(2099));
  late _Listings listings;
  late _Applications applications;
  late _Notices notices;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    listings = _Listings()..current = listing;
    applications = _Applications();
    notices = _Notices();
  });

  Future<AppLocalizations> open(WidgetTester tester, Locale locale,
      {bool demo = false}) async {
    final old = DemoStore.instance.demoMode;
    DemoStore.instance.demoMode = demo;
    addTearDown(() => DemoStore.instance.demoMode = old);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          requestRepositoryProvider.overrideWithValue(listings),
          applicationRepositoryProvider.overrideWithValue(applications),
          notificationRepositoryProvider.overrideWithValue(notices),
        ],
        child: MaterialApp(
            locale: locale,
            theme: ThemeData.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.25)),
                child: child!),
            home: Scaffold(
                body: Consumer(
                    builder: (ctx, ref, _) => TextButton(
                        onPressed: () => showInterestFlow(ctx, ref, listing,
                            uid: 'me', actorName: 'Me'),
                        child: const Text('Open')))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.byType(InterestSheet)))!;
  }

  Future<void> submit(WidgetTester tester) async {
    final button = find.byType(FilledButton);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('Editable intro stays in this tab until submission $locale',
        (tester) async {
      final t = await open(tester, locale);
      final insert = find.text(t.noteInsert);
      await tester.ensureVisible(insert);
      await tester.pumpAndSettle();
      await tester.tap(insert);
      await tester.pumpAndSettle();
      expect(find.text(t.noteAsk), findsOneWidget);
      expect(applications.sent, isEmpty);
      await tester.enterText(find.byType(TextField), 'Saturday 11');
      await tester.pumpAndSettle();
      expect(find.text(t.noteInsert), findsNothing);
      Future<void> reopen() async {
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await reopen();
      expect(find.text(t.noteRestored), findsOneWidget);
      expect(find.text('Saturday 11'), findsOneWidget);
      await submit(tester);
      expect(applications.sent, [('Saturday 11', false)]);
      await reopen();
      expect(find.text('Saturday 11'), findsNothing);
      expect(find.text(t.noteRestored), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Confirm a newly full listing and retain note $locale',
        (tester) async {
      final t = await open(tester, locale);
      expect(find.text(listing.title), findsOneWidget);
      expect(find.text(t.applyNext), findsOneWidget);
      await tester.enterText(find.byType(TextField), ' Saturday ');
      listings.current = listing.copyWith(participants: ['someone']);
      await submit(tester);
      expect(applications.sent, isEmpty);
      expect(find.text(t.applyChanged), findsOneWidget);
      expect(find.text(t.applyWait), findsOneWidget);
      await submit(tester);
      expect(applications.sent, [('Saturday', true)]);
      expect(notices.attempts, 1);
      expect(find.text(t.waitlistSnack), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Unavailable, closed and changed listings do not send',
      (tester) async {
    final t = await open(tester, const Locale('tr'));
    for (final current in [
      null,
      listing.copyWith(status: 'closed'),
      listing.copyWith(title: 'Edited')
    ]) {
      listings.current = current;
      await submit(tester);
      expect(
          find.text(current?.status == 'closed'
              ? t.statusClosed
              : t.applyUnavailable),
          findsOneWidget);
    }
    expect(applications.sent, isEmpty);
    expect(notices.attempts, 0);
    await tester.ensureVisible(find.byTooltip(t.commonClose));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(t.commonClose));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(InterestSheet), findsOneWidget);
  });

  testWidgets(
      'A write failure keeps the note and a duplicate skips notifications',
      (tester) async {
    final t = await open(tester, const Locale('tr'));
    await tester.enterText(find.byType(TextField), 'Merhaba');
    applications.fail = true;
    await submit(tester);
    expect(find.text(t.interestFailedSnack), findsOneWidget);
    expect(find.text('Merhaba'), findsOneWidget);
    applications.fail = false;
    applications.duplicate = true;
    await submit(tester);
    expect(find.text(t.alreadyInterestedSnack), findsOneWidget);
    expect(notices.attempts, 0);
  });

  testWidgets('Demo is explicit and repeated taps send only once',
      (tester) async {
    final t = await open(tester, const Locale('en'), demo: true);
    expect(find.text(t.applyDemo), findsOneWidget);
    applications.delay = Completer<bool>();
    final button = find.byType(FilledButton);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    expect(applications.sent, [('', false)]);
    applications.delay!.complete(true);
    await tester.pumpAndSettle();
    expect(find.text(t.demoOwnerReplied), findsOneWidget);
    expect(notices.attempts, 1);
  });
}
