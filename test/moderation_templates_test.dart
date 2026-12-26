import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/constants.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/listing_draft.dart';
import 'package:mutual_aid_swap_app/core/listing_templates.dart';
import 'package:mutual_aid_swap_app/core/models/warning_model.dart';
import 'package:mutual_aid_swap_app/core/repositories/moderation_repository.dart';
import 'package:mutual_aid_swap_app/core/taxonomy.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/moderation_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/request_form.dart';

void main() {
  group('listing templates', () {
    test('unique ids, valid codes, durations and capacities', () {
      final ids = kListingTemplates.map((t) => t.id).toSet();
      expect(ids.length, kListingTemplates.length);
      expect(kListingTemplates.length, greaterThanOrEqualTo(8));
      for (final t in kListingTemplates) {
        expect(t.kind, isIn(['request', 'offer']), reason: t.id);
        expect(kCategoryCodes, contains(t.category), reason: t.id);
        if (t.subcategory.isNotEmpty) {
          expect(kSubSkills[t.category], contains(t.subcategory),
              reason: t.id);
        }
        expect(validDayOptionsFor(t.kind), contains(t.validDays),
            reason: t.id);
        expect(t.capacity, inInclusiveRange(1, 20), reason: t.id);
      }
      // Both sides of the marketplace are covered.
      expect(kListingTemplates.any((t) => t.kind == 'request'), isTrue);
      expect(kListingTemplates.any((t) => t.kind == 'offer'), isTrue);
    });

    test('title/description valid and distinct in every locale', () async {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = await AppLocalizations.delegate.load(locale);
        final titles = <String>{};
        for (final t in kListingTemplates) {
          expect(isListingTitleValid(t.title(l10n)), isTrue,
              reason: '${locale.languageCode}/${t.id} title');
          expect(isListingDescriptionValid(t.description(l10n)), isTrue,
              reason: '${locale.languageCode}/${t.id} description');
          titles.add(t.title(l10n));
        }
        expect(titles.length, kListingTemplates.length,
            reason: locale.languageCode);
      }
    });
  });

  group('warnings', () {
    test('reason codes are the rules allowlist', () {
      expect(kWarningReasons, [
        'spam',
        'inappropriate',
        'safety',
        'misleading',
        'no_show',
        'other',
      ]);
    });

    test('warning entry json roundtrip', () {
      final w = WarningEntry(
        id: 'w1',
        userId: 'u1',
        adminId: 'a1',
        reason: 'no_show',
        note: 'second time',
        reportId: 'r1',
        listingId: 'l1',
        createdAt: DateTime(2026, 12, 26),
      );
      final back = WarningEntry.fromJson(w.toJson());
      expect(back.id, 'w1');
      expect(back.userId, 'u1');
      expect(back.reason, 'no_show');
      expect(back.note, 'second time');
      expect(back.createdAt, DateTime(2026, 12, 26));
    });

    test('notification carries warning payload', () {
      final n = AppNotification(
        id: 'n1',
        type: NotificationType.adminWarning,
        warningReason: 'spam',
        warningNote: 'stop',
      );
      final back = AppNotification.fromJson(n.toJson());
      expect(back.type, 'admin_warning');
      expect(back.warningReason, 'spam');
      expect(back.warningNote, 'stop');
    });

    test('demo warn stores record and notifies demo user only', () async {
      final store = DemoStore.instance;
      final repo = ModerationRepository(demo: true);
      final before = store.notifications.length;
      await repo.warnUser(
          uid: 'someone-else', adminId: 'admin', reason: 'spam');
      expect((await repo.warningsFor('someone-else')).length, 1);
      // No inbox for seed users: demo user sees nothing.
      expect(store.notifications.length, before);
      await repo.warnUser(
          uid: DemoStore.demoUid,
          adminId: 'admin',
          reason: 'safety',
          note: 'careful');
      final mine = await repo.warningsFor(DemoStore.demoUid);
      expect(mine.first.reason, 'safety');
      expect(store.notifications.first.type, NotificationType.adminWarning);
      expect(store.notifications.first.warningNote, 'careful');
      store.warnings.removeWhere((w) => w.adminId == 'admin');
      store.notifications
          .removeWhere((n) => n.type == NotificationType.adminWarning);
    });
  });

  group('bulk moderation + history (demo)', () {
    test('bulk status update and per-field history', () async {
      final store = DemoStore.instance;
      final repo = ModerationRepository(demo: true);
      Map<String, dynamic> report(String id, String owner, String reporter,
              String listing, String status) =>
          {
            'id': id,
            'listingId': listing,
            'ownerId': owner,
            'reporterId': reporter,
            'reason': 'spam',
            'status': status,
            'createdAt': DateTime(2026, 12, 26).toIso8601String(),
          };
      store.reports.addAll([
        report('bulk-1', 'owner-x', 'rep-a', 'list-1', 'open'),
        report('bulk-2', 'owner-x', 'rep-b', 'list-2', 'open'),
        report('bulk-3', 'owner-y', 'rep-a', 'list-1', 'open'),
      ]);
      addTearDown(() =>
          store.reports.removeWhere((r) => '${r['id']}'.startsWith('bulk-')));

      final count =
          await repo.setReportStatuses(['bulk-1', 'bulk-2'], 'reviewed');
      expect(count, 2);
      final byOwner = await repo.reportHistory('ownerId', 'owner-x');
      expect(byOwner.map((r) => r.id), containsAll(['bulk-1', 'bulk-2']));
      expect(byOwner.every((r) => r.status == 'reviewed'), isTrue);
      final byReporter = await repo.reportHistory('reporterId', 'rep-a');
      expect(byReporter.map((r) => r.id), containsAll(['bulk-1', 'bulk-3']));
      final byListing = await repo.reportHistory('listingId', 'list-1');
      expect(byListing.map((r) => r.id), containsAll(['bulk-1', 'bulk-3']));
      expect(await repo.setReportStatuses(const [], 'dismissed'), 0);
    });
  });

  group('widgets', () {
    Widget wrap(Widget child) => ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: child,
          ),
        );

    testWidgets('moderation bulk bar appears after selecting a report',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      store.reports.add({
        'id': 'widget-report-1',
        'listingId': 'demo-2',
        'ownerId': 'seed-demo-2',
        'reporterId': 'seed-demo-5',
        'reason': 'spam',
        'status': 'open',
        'createdAt': DateTime.now().toIso8601String(),
      });
      addTearDown(() =>
          store.reports.removeWhere((r) => r['id'] == 'widget-report-1'));
      await tester.pumpWidget(wrap(const ModerationScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsWidgets);
      // Select-all is the first checkbox.
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.text('Dismiss'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('template picker prefills the form', (tester) async {
      DemoStore.instance.demoMode = true;
      await tester.pumpWidget(wrap(const Scaffold(body: RequestFormDialog())));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start from a template'));
      await tester.pumpAndSettle();
      expect(find.text('Extra soup to share'), findsOneWidget);
      await tester.tap(find.text('Extra soup to share'));
      await tester.pumpAndSettle();
      // Form title field now holds the template title.
      final titleField = tester.widget<TextField>(find.byType(TextField).first);
      expect(titleField.controller!.text, 'Extra soup to share');
      expect(tester.takeException(), isNull);
    });
  });
}
