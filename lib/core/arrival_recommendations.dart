import 'event_time.dart';
import 'feed_personalization.dart';
import 'models/request_model.dart';
import 'models/user_model.dart';

enum ArrivalReason { skill, need, area, language, interest, recent }

typedef ArrivalRank = ({int score, ArrivalReason? reason});

/// Inputs come from the viewer's authorized feed. No additional owner reads.
class ArrivalRecommendations {
  final UserModel viewer;
  final Set<String> interests;
  final DateTime now;
  final List<RequestModel> listings;
  late final FeedPersonalization _personal = FeedPersonalization(
      uid: viewer.uid,
      interests: interests,
      skills: viewer.skills,
      openRequests: listings);

  ArrivalRecommendations(
      {required this.viewer,
      required this.interests,
      required this.now,
      required String city,
      required String country,
      required Iterable<RequestModel> source,
      required bool Function(String) blocked})
      : listings = source.where((r) {
          if (!r.isOpen ||
              !r.expiresAt.isAfter(now) ||
              blocked(r.ownerId) ||
              r.isCommunityOnly) {
            return false;
          }
          if (city.trim().isEmpty || _norm(r.city) != _norm(city)) return false;
          if (country.isNotEmpty &&
              r.countryCode.isNotEmpty &&
              _norm(r.countryCode) != _norm(country)) {
            return false;
          }
          final start = r.isGroup ? eventStart(r.description) : null;
          return start == null || start.isAfter(now);
        }).toList();

  static String _norm(String s) => s.trim().toLowerCase();
  ArrivalRank rank(RequestModel r) {
    final reason = _personal.rank(r, null).reason;
    final skill = reason == FeedReason.skill;
    final need = reason == FeedReason.request;
    final topic = interests.contains(r.offerCategory);
    final area = _norm(viewer.locationLabel);
    final sameArea = area.endsWith(', ${_norm(viewer.city)}') &&
        _norm(viewer.city) == _norm(r.city) &&
        _norm(viewer.countryCode) == _norm(r.countryCode) &&
        area == _norm(r.locationLabel);
    const languages = {
      'dutch': 'nl',
      'english': 'en',
      'german': 'de',
      'turkish': 'tr'
    };
    final language = languages[r.subcategory];
    final speaks = language != null && viewer.languages.contains(language);
    final age = now.difference(r.createdAt);
    final recent = !age.isNegative && age <= const Duration(hours: 48);
    return (
      score: (sameArea ? 30 : 0) +
          (topic ? 25 : 0) +
          (speaks ? 15 : 0) +
          (recent ? 15 : 0) +
          (skill || need ? 10 : 0) +
          (r.hasPhoto ? 5 : 0),
      reason: skill
          ? ArrivalReason.skill
          : need
              ? ArrivalReason.need
              : sameArea
                  ? ArrivalReason.area
                  : speaks
                      ? ArrivalReason.language
                      : topic
                          ? ArrivalReason.interest
                          : recent
                              ? ArrivalReason.recent
                              : null
    );
  }

  late final matches =
      listings.where((r) => r.ownerId != viewer.uid && !r.isFull).toList();
  late final ranks = {for (final r in matches) r.id: rank(r)};
  List<RequestModel> forTopic(bool Function(RequestModel) include) {
    return matches.where(include).toList()
      ..sort((a, b) {
        final score = ranks[b.id]!.score.compareTo(ranks[a.id]!.score);
        if (score != 0) return score;
        final date = b.createdAt.compareTo(a.createdAt);
        return date != 0 ? date : a.id.compareTo(b.id);
      });
  }
}
