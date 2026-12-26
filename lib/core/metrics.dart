import 'models/application_model.dart';
import 'models/request_model.dart';
import 'models/user_model.dart';

/// Owner/admin pilot metrics, computed client-side from data the
/// admin can already read (listings, applications, public
/// profiles). No analytics service, no extra tracking: counts only,
/// derived from existing documents at view time.
class PilotMetrics {
  final int users;
  final int listings;
  final int openListings;
  final int offers;
  final int requests;
  final int applications;
  final int matches; // applications that reached active/completed
  final int completedHelps;
  final int chatting; // owner started a chat (response signal)
  final Map<String, int> referralCounts;

  const PilotMetrics({
    required this.users,
    required this.listings,
    required this.openListings,
    required this.offers,
    required this.requests,
    required this.applications,
    required this.matches,
    required this.completedHelps,
    required this.chatting,
    required this.referralCounts,
  });

  /// Share of applications the owner responded to (chat started,
  /// selected or completed) — the pilot's response-rate signal.
  double get responseRate =>
      applications == 0 ? 0 : (chatting + matches) / applications;

  /// Share of matches that finished as completed help.
  double get completionRate =>
      matches == 0 ? 0 : completedHelps / matches;
}

PilotMetrics computePilotMetrics({
  required List<UserModel> users,
  required List<RequestModel> listings,
  required List<ApplicationModel> applications,
}) {
  final referrals = <String, int>{};
  for (final u in users) {
    if (u.referralSource.isNotEmpty) {
      referrals[u.referralSource] = (referrals[u.referralSource] ?? 0) + 1;
    }
  }
  bool isMatch(ApplicationModel a) =>
      a.status == 'active' || a.status == 'completed';
  return PilotMetrics(
    users: users.length,
    listings: listings.length,
    openListings: listings.where((r) => r.isOpen && !r.isExpired).length,
    offers: listings.where((r) => r.isOffer).length,
    requests: listings.where((r) => !r.isOffer).length,
    applications: applications.length,
    matches: applications.where(isMatch).length,
    completedHelps:
        applications.where((a) => a.status == 'completed').length,
    chatting: applications.where((a) => a.status == 'chatting').length,
    referralCounts: referrals,
  );
}
