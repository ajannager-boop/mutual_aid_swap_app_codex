import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/application_flow.dart';
import 'package:mutual_aid_swap_app/core/repositories/notification_repository_impl.dart';
import 'package:mutual_aid_swap_app/core/repositories/safety_repository.dart';

void main() {
  group('canSelectInto (selection transaction capacity check)', () {
    test('owner alone, capacity 1: first applicant fits', () {
      expect(
        canSelectInto(
          participants: const ['owner'],
          ownerId: 'owner',
          capacity: 1,
          applicantId: 'a',
        ),
        isTrue,
      );
    });

    test('full listing rejects another applicant', () {
      expect(
        canSelectInto(
          participants: const ['owner', 'a'],
          ownerId: 'owner',
          capacity: 1,
          applicantId: 'b',
        ),
        isFalse,
      );
    });

    test('already-selected applicant stays selectable (idempotent)', () {
      expect(
        canSelectInto(
          participants: const ['owner', 'a'],
          ownerId: 'owner',
          capacity: 1,
          applicantId: 'a',
        ),
        isTrue,
      );
    });

    test('group capacity counts accepted, not the owner', () {
      expect(
        canSelectInto(
          participants: const ['owner', 'a', 'b'],
          ownerId: 'owner',
          capacity: 3,
          applicantId: 'c',
        ),
        isTrue,
      );
      expect(
        canSelectInto(
          participants: const ['owner', 'a', 'b', 'c'],
          ownerId: 'owner',
          capacity: 3,
          applicantId: 'd',
        ),
        isFalse,
      );
    });
  });

  group('deterministic ids (anti-flood / retraction)', () {
    test('report id is reporter + target type + target', () {
      expect(reportDocId('u1', 'message', 'm9'), 'report_u1_message_m9');
      expect(reportDocId('u1', 'listing', 'l2'), 'report_u1_listing_l2');
    });

    test('notification key is type + target + actor + day', () {
      final key = notificationDedupeKey(
        type: 'application_accepted',
        actorId: 'owner1',
        listingId: 'l2',
        applicationId: 'l2_a1',
        day: DateTime(2026, 12, 26),
      );
      expect(key, 'application_accepted_l2_a1_owner1_20261226');
    });

    test('notification key falls back to listing id', () {
      final key = notificationDedupeKey(
        type: 'event_cancelled',
        actorId: 'owner1',
        listingId: 'l2',
        day: DateTime(2026, 1, 5),
      );
      expect(key, 'event_cancelled_l2_owner1_20260105');
    });
  });
}
