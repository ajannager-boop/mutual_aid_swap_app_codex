import 'categories.dart';

/// Skill options share the category codes: what you can offer uses the
/// same vocabulary as what people request, so matching stays trivial.
final List<String> kSkillOptions = [
  for (final skills in kSubSkills.values) ...skills,
];

/// Listing lifetime options. Requests are short-lived; offers
/// (skills/services) stay relevant much longer. On expiry a listing
/// becomes inactive, never deleted, and can be republished in one tap.
const List<int> kRequestDayOptions = [7, 14, 30];
const List<int> kOfferDayOptions = [7, 30, 90];

List<int> validDayOptionsFor(String kind) =>
    kind == 'offer' ? kOfferDayOptions : kRequestDayOptions;

int defaultValidDaysFor(String kind) => kind == 'offer' ? 30 : 14;

/// App version shown in Settings/About. Release builds inject it
/// from pubspec.yaml via --dart-define=APP_VERSION=<version>; the
/// fallback must be bumped together with pubspec.yaml.
const String kAppVersion =
    String.fromEnvironment('APP_VERSION', defaultValue: '1.0.2+3');
