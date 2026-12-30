import 'models/request_model.dart';
import 'taxonomy.dart';

enum FeedReason { skill, request, interest, nearby }

typedef FeedRank = ({int score, FeedReason? reason});

/// Rank only listings the feed has already allowed. Never infer a different
/// specific skill just because two activities belong to the same category.
class FeedPersonalization {
  final String uid;
  final Set<String> interests;
  final Set<String> _skills;
  final Set<String> _needs = {};
  final Set<String> _generalNeeds = {};
  final Set<String> _categories = {};

  FeedPersonalization(
      {required this.uid,
      required this.interests,
      required List<String> skills,
      required Iterable<RequestModel> openRequests})
      : _skills = skills.toSet() {
    for (final r in openRequests) {
      if (r.ownerId != uid || r.isOffer) continue;
      _categories.add(r.offerCategory);
      if (r.subcategory.isEmpty) {
        _generalNeeds.add(r.offerCategory);
      } else {
        _needs.add(r.subcategory);
      }
    }
  }

  FeedRank rank(RequestModel r, double? km) {
    if (r.ownerId == uid || r.isFull) return (score: 0, reason: null);
    final category = r.offerCategory;
    final skill = r.subcategory;
    final canHelp = !r.isOffer &&
        (_skills.contains(category) ||
            (skill.isNotEmpty
                ? _skills.contains(skill)
                : _skills.any((s) => kSkillCategory[s] == category)));
    final need = r.isOffer &&
        (_generalNeeds.contains(category) ||
            (skill.isEmpty
                ? _categories.contains(category)
                : _needs.contains(skill)));
    final topic = interests.contains(category);
    final distance = km == null || km < 0
        ? 0
        : km <= 2
            ? 4
            : km <= 5
                ? 3
                : km <= 10
                    ? 2
                    : km <= 20
                        ? 1
                        : 0;
    return (
      score: (canHelp || need ? 8 : 0) + (topic ? 5 : 0) + distance,
      reason: canHelp
          ? FeedReason.skill
          : need
              ? FeedReason.request
              : topic
                  ? FeedReason.interest
                  : distance > 0
                      ? FeedReason.nearby
                      : null,
    );
  }
}
