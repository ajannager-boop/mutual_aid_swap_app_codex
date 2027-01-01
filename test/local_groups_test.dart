import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/local_groups.dart';
import 'package:mutual_aid_swap_app/core/models/community_model.dart';

void main() {
  CommunityModel group(String name,
          {String area = 'Strijp, Eindhoven', String owner = 'x'}) =>
      CommunityModel(
          id: name,
          name: name,
          areaLabel: area,
          ownerId: owner,
          createdAt: DateTime(2026));
  NearbyGroup? pick(List<CommunityModel> groups,
          {Set<String> ids = const {}}) =>
      suggestLocalGroup(
          groups: groups,
          city: 'Eindhoven',
          uid: 'me',
          topic: LocalTopic.bike,
          matchingGroupIds: ids,
          blocked: (id) => id == 'blocked');
  test('Area is explicit and joined or blocked groups are excluded', () {
    expect(
        pick([
          group('Bike', area: 'Eindhovenaar'),
          group('Fiets', owner: 'me'),
          group('Bisiklet', owner: 'blocked')
        ]),
        isNull);
    expect(pick([group('Veldhoven', area: 'Eindhoven & Veldhoven')])?.reason,
        GroupReason.area);
  });
  test('Local listings outrank multilingual topic terms and city-only results',
      () {
    final groups = [group('Coffee'), group('Bisiklet')];
    expect(pick(groups)?.group.id, 'Bisiklet');
    expect(pick(groups, ids: {'Coffee'})?.reason, GroupReason.listing);
    expect(LocalTopic.bike.mentions('Fahrrad & Fiets'), isTrue);
    expect(LocalTopic.home.mentions('bike repairs'), isFalse);
  });
}
