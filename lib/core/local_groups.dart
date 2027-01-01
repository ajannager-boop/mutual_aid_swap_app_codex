import 'models/request_model.dart';
import 'listing_discovery.dart';
import 'models/community_model.dart';

/// Area labels are supplied by organisers. Never infer proximity from
/// mentions in descriptions or a partial match such as "Eindhovenaar".
bool inCommunityArea(CommunityModel group, String city) {
  final key = foldForSearch(city.trim());
  return key.isNotEmpty &&
      foldForSearch(group.areaLabel)
          .split(RegExp(r'[,/&;|()]|\s+[-–·]\s+'))
          .any((part) => part.trim() == key);
}

enum LocalTopic {
  language({
    'taal',
    'taalcafé',
    'nederlands',
    'dutch',
    'language',
    'english',
    'dil',
    'ingilizce',
    'hollandaca',
    'sprache',
    'sprachcafé',
    'niederländisch'
  }),
  home({
    'verhuizen',
    'klussen',
    'gereedschap',
    'meubels',
    'moving',
    'furniture',
    'tools',
    'taşınma',
    'mobilya',
    'tamirat',
    'umzug',
    'möbel',
    'werkzeug'
  }),
  bike({
    'fiets',
    'fietsen',
    'fietshulp',
    'fietsreparatie',
    'bike',
    'bikes',
    'cycling',
    'bicycle',
    'bisiklet',
    'fahrrad',
    'radfahren'
  }),
  social({
    'wandelen',
    'wandelgroep',
    'koffie',
    'kennismaken',
    'walking',
    'walks',
    'coffee',
    'meetup',
    'newcomers',
    'kahve',
    'tanışma',
    'yürüyüş',
    'spaziergang',
    'kaffee',
    'treffen'
  });

  final Set<String> terms;
  const LocalTopic(this.terms);
  List<String> get skills => switch (this) {
        LocalTopic.language => const [
            'conversation_practice',
            'dutch',
            'english',
            'turkish',
            'german'
          ],
        LocalTopic.home => const [
            'furniture_assembly',
            'moving_help',
            'moving_transport',
            'heavy_lifting',
            'small_repairs'
          ],
        LocalTopic.bike => const ['bike_repair', 'cycling_tour'],
        LocalTopic.social => const ['walking_buddy'],
      };
  bool matches(RequestModel r) =>
      skills.contains(r.subcategory) ||
      (this == LocalTopic.social && r.offerCategory == 'social');

  bool mentions(String text) => foldForSearch(text)
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .any(terms.contains);
}

enum GroupReason { listing, name, description, area }

typedef NearbyGroup = ({CommunityModel group, GroupReason reason});

NearbyGroup? suggestLocalGroup({
  required Iterable<CommunityModel> groups,
  required String city,
  required String uid,
  required LocalTopic topic,
  required Set<String> matchingGroupIds,
  required bool Function(String) blocked,
}) {
  final options = <NearbyGroup>[];
  for (final g in groups) {
    if (g.id.isEmpty ||
        g.ownerId.isEmpty ||
        g.isMember(uid) ||
        blocked(g.ownerId) ||
        !inCommunityArea(g, city)) {
      continue;
    }
    final reason = matchingGroupIds.contains(g.id)
        ? GroupReason.listing
        : topic.mentions(g.name)
            ? GroupReason.name
            : topic.mentions(g.description)
                ? GroupReason.description
                : GroupReason.area;
    options.add((group: g, reason: reason));
  }
  options.sort((a, b) {
    final priority = a.reason.index.compareTo(b.reason.index);
    if (priority != 0) return priority;
    final date = b.group.createdAt.compareTo(a.group.createdAt);
    return date != 0 ? date : a.group.id.compareTo(b.group.id);
  });
  return options.firstOrNull;
}
