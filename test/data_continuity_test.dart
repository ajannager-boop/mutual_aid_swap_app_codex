import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/message_model.dart';
import 'package:mutual_aid_swap_app/core/models/notification_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/models/user_model.dart';
import 'package:mutual_aid_swap_app/core/prefs_migration.dart';

/// Old-version document fixtures: shapes written by earlier app
/// versions must keep parsing with their meaning intact
/// (docs/DATA_CONTINUITY.md). Add a fixture whenever a stored
/// shape changes.
void main() {
  group('legacy listing shapes', () {
    test('pre-taxonomy, pre-capacity, pre-photo listing', () {
      final r = RequestModel.fromJson({
        'ownerId': 'u1',
        'ownerName': 'Ayşe',
        'title': 'Eski ilan',
        'description': 'eski açıklama',
        'offerCategory': 'repair', // legacy code -> home_repair
        'kind': 'request',
        'status': 'open',
        'locationLabel': 'Eindhoven',
        'latitude': 51.4416, // precise legacy coords
        'longitude': 5.4697,
        'createdAt': '2026-12-20T10:00:00.000Z',
        'expiresAt': '2027-01-03T10:00:00.000Z',
        // no capacity, participants, hasPhoto, subcategory, city
      }, id: 'old1');
      expect(r.offerCategory, 'home_repair');
      expect(r.capacity, 1);
      expect(r.participants, isEmpty);
      expect(r.hasPhoto, isFalse);
      expect(r.photoCount, 0);
      expect(r.latitude, 51.44); // rounded on read
      expect(r.longitude, 5.47);
      expect(r.isOpen, isTrue);
    });

    test('single-photo era: hasPhoto without photoCount reads as 1', () {
      final r = RequestModel.fromJson({
        'ownerId': 'u1',
        'title': 't',
        'description': 'd',
        'offerCategory': 'food',
        'expiresAt': '2027-01-03T10:00:00.000Z',
        'hasPhoto': true,
      }, id: 'old2');
      expect(r.photoCount, 1);
      expect(r.hasPhoto, isTrue);
    });

    test('photoCount clamps to 4 and drives hasPhoto', () {
      final r = RequestModel.fromJson({
        'ownerId': 'u1',
        'title': 't',
        'description': 'd',
        'offerCategory': 'food',
        'expiresAt': '2027-01-03T10:00:00.000Z',
        'hasPhoto': false,
        'photoCount': 9,
      }, id: 'new1');
      expect(r.photoCount, 4);
      expect(r.hasPhoto, isTrue);
    });

    test('wrong-typed values never throw', () {
      final r = RequestModel.fromJson({
        'ownerId': 42,
        'title': null,
        'description': 'd',
        'offerCategory': 'lessons',
        'capacity': '6',
        'participants': 'only-me',
        'hasPhoto': 'true',
        'repeatDays': '30',
        'createdAt': 1766000000000, // epoch millis
        'expiresAt': 'not-a-date',
        'latitude': '51.44',
      }, id: 'old3');
      expect(r.ownerId, '42');
      expect(r.offerCategory, 'education');
      expect(r.capacity, 6);
      expect(r.participants, ['only-me']);
      expect(r.photoCount, 1);
      expect(r.repeatDays, 30);
      expect(r.latitude, 51.44);
    });

    test('round-trip keeps meaning', () {
      final original = RequestModel(
        id: 'r1',
        ownerId: 'u1',
        title: 't',
        description: 'd',
        offerCategory: 'food',
        expiresAt: DateTime.utc(2027, 2, 1),
        capacity: 5,
        photoCount: 3,
        participants: const ['u1', 'u2'],
      );
      final back = RequestModel.fromJson(original.toJson());
      expect(back.photoCount, 3);
      expect(back.hasPhoto, isTrue);
      expect(back.capacity, 5);
      expect(back.participants, ['u1', 'u2']);
    });
  });

  group('legacy application / message / profile / notification', () {
    test('pre-selection application: accepted maps to active', () {
      final a = ApplicationModel.fromJson({
        'requestId': 'r1',
        'ownerId': 'o',
        'applicantId': 'b',
        'status': 'accepted',
        'createdAt': '2026-12-20T10:00:00.000Z',
      }, id: 'r1_b');
      expect(a.status, 'active');
      expect(a.rsvp, '');
      expect(a.intro, '');
    });

    test('pre-kind message reads as text', () {
      final m = MessageModel.fromJson({
        'applicationId': 'r1_b',
        'senderId': 'b',
        'text': 'merhaba',
        'createdAt': '2026-12-20T10:00:00.000Z',
      }, id: 'm1');
      expect(m.kind, 'text');
      expect(m.isPhoto, isFalse);
      expect(m.read, isFalse);
    });

    test('legacy profile with category skills and inline email', () {
      final u = UserModel.fromJson({
        'name': 'Ercan',
        'email': 'e@example.com',
        'skills': ['repair', 'lessons'],
        'createdAt': '2026-12-20T10:00:00.000Z',
      }, uid: 'u9');
      expect(u.skills, containsAll(['home_repair', 'education']));
      expect(u.referralSource, '');
      expect(u.languages, isEmpty);
      // Empty referral is omitted from writes so profile saves can
      // never erase a stored one.
      expect(u.toJson().containsKey('referralSource'), isFalse);
      final withRef = u.copyWith(referralSource: 'qr');
      expect(withRef.toJson()['referralSource'], 'qr');
      expect(UserModel.fromJson(withRef.toJson(), uid: 'u9').referralSource,
          'qr');
    });

    test('free-text legacy notification still parses', () {
      final n = AppNotification.fromJson({
        'title': 'Yeni ilgi',
        'body': 'Birisi ilgilendi',
        'createdAt': '2026-12-20T10:00:00.000Z',
        'read': true,
      }, id: 'n1');
      expect(n.type, '');
      expect(n.title, 'Yeni ilgi');
      expect(n.read, isTrue);
    });
  });

  group('prefs migration', () {
    test('fresh install: language not chosen, defaults filled', () {
      final m = migratePrefs({});
      expect(m.values[kLanguageChosenKey], isFalse);
      expect(m.values[kPresenceEnabledKey], isTrue);
      expect(m.values[kPrefsSchemaKey], kPrefsSchemaVersion);
    });

    test('existing user is never forced into language selection', () {
      for (final stored in [
        {'onboarding_seen': true},
        {'language_code': 'tr'},
        {'demo_mode': true},
        {'demo_mode': false, 'onboarding_seen': true, 'theme_mode': 'dark'},
      ]) {
        final m = migratePrefs(stored);
        expect(m.values[kLanguageChosenKey], isTrue, reason: '$stored');
      }
    });

    test('user choices are preserved, nothing deleted', () {
      final stored = <String, Object?>{
        'onboarding_seen': true,
        'theme_mode': 'dark',
        'language_code': 'nl',
        'language_chosen': true,
        'presence_enabled': false,
        'demo_requests': '[{"id":"mine"}]',
        'recent_searches_v1': ['bike'],
      };
      final m = migratePrefs(stored);
      for (final e in stored.entries) {
        expect(m.values[e.key], e.value, reason: e.key);
      }
      expect(m.changedKeys, {kPrefsSchemaKey, kInstallHintDismissedKey});
    });

    test('downgrade guard: newer schema left untouched', () {
      final stored = <String, Object?>{
        kPrefsSchemaKey: kPrefsSchemaVersion + 5,
        'future_key': 'keep-me',
      };
      final m = migratePrefs(stored);
      expect(m.changedKeys, isEmpty);
      expect(m.values, stored);
    });

    test('migration is idempotent', () {
      final once = migratePrefs({'onboarding_seen': true});
      final twice = migratePrefs(once.values);
      expect(twice.changedKeys, isEmpty);
      expect(twice.values, once.values);
    });
  });
}
