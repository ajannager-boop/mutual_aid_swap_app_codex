import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/arrival_recommendations.dart';
import 'package:mutual_aid_swap_app/core/event_time.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/models/user_model.dart';

void main() {
  final now = DateTime(2030, 5, 11, 14);
  final user = UserModel(
      uid: 'me',
      name: 'Test',
      city: 'Eindhoven',
      countryCode: 'NL',
      locationLabel: 'Strijp, Eindhoven',
      languages: ['nl'],
      skills: ['dutch']);
  final post = RequestModel(
      id: 'a',
      ownerId: 'n',
      title: 'Dutch',
      description: 'Practice speaking',
      offerCategory: 'education',
      subcategory: 'dutch',
      locationLabel: 'Strijp, Eindhoven',
      countryCode: 'NL',
      city: 'Eindhoven',
      createdAt: now,
      expiresAt: now.add(const Duration(days: 4)),
      hasPhoto: true);
  ArrivalRecommendations guide(List<RequestModel> rows) =>
      ArrivalRecommendations(
          viewer: user,
          interests: {'education'},
          now: now,
          city: 'Eindhoven',
          country: 'NL',
          source: rows,
          blocked: (id) => id == 'blocked');
  test(
      'Public local results exclude own, blocked, private, full and stale listings',
      () {
    final rows = [
      post,
      post.copyWith(ownerId: 'me'),
      post.copyWith(ownerId: 'blocked'),
      post.copyWith(city: 'Rotterdam'),
      post.copyWith(countryCode: 'DE'),
      post.copyWith(communityId: 'other', visibility: 'community'),
      post.copyWith(participants: ['someone']),
      post.copyWith(status: 'closed'),
      post.copyWith(expiresAt: now),
      post.copyWith(groupActivity: true, description: eventStamp(now))
    ];
    expect(guide(rows).matches, [post]);
  });
  test('Area, language, recency and skill use explicit fields', () {
    final g = guide([post]);
    expect(g.rank(post).score, 100);
    expect(g.rank(post).reason, ArrivalReason.skill);
    expect(g.rank(post.copyWith(locationLabel: 'Eindhoven')).score, 70);
    expect(g.rank(post.copyWith(subcategory: 'german')).score, 75);
    expect(
        g
            .rank(post.copyWith(
                createdAt: now.subtract(const Duration(hours: 49))))
            .score,
        85);
  });
  test('Relevant offer gets a reason and stable ordering', () {
    final offer = post.copyWith(
        kind: 'offer',
        id: 'offer',
        createdAt: now.subtract(const Duration(hours: 1)));
    final g = guide([
      post.copyWith(ownerId: 'me'),
      post.copyWith(id: 'other', locationLabel: 'Eindhoven'),
      offer
    ]);
    expect(g.forTopic((r) => true).first.id, 'offer');
    expect(g.ranks['offer']!.reason, ArrivalReason.need);
    expect(g.forTopic((r) => r.offerCategory == 'food'), isEmpty);
  });
}
