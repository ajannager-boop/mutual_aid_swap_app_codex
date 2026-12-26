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

/// Per-community pilot numbers for the admin view: members,
/// listings (total/open/community-only), completed helps and
/// response rate among applications to that community's listings.
class CommunityPilotMetrics {
  final String communityId;
  final String name;
  final int members;
  final int listings;
  final int openListings;
  final int communityOnlyListings;
  final int applications;
  final int completedHelps;
  final int chatting;
  final int matches;

  const CommunityPilotMetrics({
    required this.communityId,
    required this.name,
    required this.members,
    required this.listings,
    required this.openListings,
    required this.communityOnlyListings,
    required this.applications,
    required this.completedHelps,
    required this.chatting,
    required this.matches,
  });

  double get responseRate =>
      applications == 0 ? 0 : (chatting + matches) / applications;
}

List<CommunityPilotMetrics> computeCommunityMetrics({
  required List<({String id, String name, int members})> communities,
  required List<RequestModel> listings,
  required List<ApplicationModel> applications,
}) {
  final listingCommunity = {
    for (final r in listings)
      if (r.communityId.isNotEmpty) r.id: r.communityId,
  };
  final result = <CommunityPilotMetrics>[];
  for (final c in communities) {
    final mine = listings.where((r) => r.communityId == c.id).toList();
    final apps = applications
        .where((a) => listingCommunity[a.requestId] == c.id)
        .toList();
    result.add(CommunityPilotMetrics(
      communityId: c.id,
      name: c.name,
      members: c.members,
      listings: mine.length,
      openListings: mine.where((r) => r.isOpen && !r.isExpired).length,
      communityOnlyListings: mine.where((r) => r.isCommunityOnly).length,
      applications: apps.length,
      completedHelps: apps.where((a) => a.status == 'completed').length,
      chatting: apps.where((a) => a.status == 'chatting').length,
      matches: apps
          .where((a) => a.status == 'active' || a.status == 'completed')
          .length,
    ));
  }
  result.sort((a, b) => b.members.compareTo(a.members));
  return result;
}
