import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/listing_draft.dart';
import 'package:mutual_aid_swap_app/core/listing_templates.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';

RequestModel listing({int capacity = 1, bool? groupActivity}) =>
    RequestModel(
      id: 'g1',
      ownerId: 'owner',
      title: 'Soup distribution',
      description: 'desc',
      offerCategory: 'food',
      kind: 'offer',
      capacity: capacity,
      groupActivity: groupActivity,
      expiresAt: DateTime(2027, 1, 20),
    );

void main() {
  group('group activity toggle is independent of capacity', () {
    test('many helpers, toggle off: individual 1:1 work', () {
      final r = listing(capacity: 10, groupActivity: false);
      expect(r.isGroup, isFalse);
      expect(r.capacity, 10);
    });

    test('walk, toggle on: group activity', () {
      final r = listing(capacity: 8, groupActivity: true);
      expect(r.isGroup, isTrue);
    });

    test('unlimited can be group or not', () {
      expect(listing(capacity: 0, groupActivity: true).isGroup, isTrue);
      expect(listing(capacity: 0, groupActivity: false).isGroup, isFalse);
    });

    test('legacy doc without field migrates from capacity > 1', () {
      final legacyGroup = RequestModel.fromJson({
        'ownerId': 'o',
        'title': 'Old walk',
        'description': 'd',
        'offerCategory': 'social',
        'capacity': 8,
        'expiresAt': '2027-01-20T00:00:00.000',
      }, id: 'old1');
      expect(legacyGroup.isGroup, isTrue);
      final legacySingle = RequestModel.fromJson({
        'ownerId': 'o',
        'title': 'Old help',
        'description': 'd',
        'offerCategory': 'food',
        'capacity': 1,
        'expiresAt': '2027-01-20T00:00:00.000',
      }, id: 'old2');
      expect(legacySingle.isGroup, isFalse);
    });

    test('explicit false survives roundtrip at capacity 10', () {
      final r = listing(capacity: 10, groupActivity: false);
      final back = RequestModel.fromJson(r.toJson(), id: r.id);
      expect(back.isGroup, isFalse);
      expect(back.capacity, 10);
    });

    test('templates: soup individual, walking group', () {
      final soup =
          kListingTemplates.firstWhere((t) => t.id == 'soup_sharing');
      final walk =
          kListingTemplates.firstWhere((t) => t.id == 'walking_group');
      expect(soup.capacity, greaterThan(1));
      expect(soup.groupActivity, isFalse);
      expect(walk.groupActivity, isTrue);
    });

    test('draft roundtrip keeps the toggle', () {
      const draft = ListingDraft(
          title: 'Walk', description: 'Sunday walk in the park',
          capacity: 8, groupActivity: true);
      final back = ListingDraft.decode(draft.encode());
      expect(back?.groupActivity, isTrue);
      expect(back?.capacity, 8);
    });
  });
}
