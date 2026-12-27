import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/connections_logic.dart';

void main() {
  group('connection buckets', () {
    test('active / waiting / finished mapping', () {
      expect(connectionBucket('chatting'), 'active');
      expect(connectionBucket('active'), 'active');
      expect(connectionBucket('pending'), 'waiting');
      expect(connectionBucket('waitlisted'), 'waiting');
      for (final s in [
        'completed',
        'rejected',
        'not_selected',
        'removed',
        'withdrawn'
      ]) {
        expect(connectionBucket(s), 'finished', reason: s);
      }
    });
  });

  group('groupByListing', () {
    test('groups preserving order', () {
      final rows = [('r1', 'a'), ('r2', 'b'), ('r1', 'c'), ('r1', 'd')];
      final g = groupByListing(rows, (r) => r.$1);
      expect(g.keys.toList(), ['r1', 'r2']);
      expect(g['r1']!.map((r) => r.$2).toList(), ['a', 'c', 'd']);
      expect(g['r2']!.length, 1);
    });
    test('empty input', () {
      expect(groupByListing(<(String, String)>[], (r) => r.$1), isEmpty);
    });
  });

  test('statusCounts summarises a group', () {
    final rows = ['pending', 'pending', 'chatting'];
    expect(statusCounts(rows, (s) => s), {'pending': 2, 'chatting': 1});
  });
}
