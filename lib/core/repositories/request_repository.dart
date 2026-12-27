import '../models/request_model.dart';

abstract class RequestRepository {
  Stream<List<RequestModel>> watchRequests();

  /// Single listing by id, or null when it does not exist / is
  /// not readable by the caller. Deep links and notification
  /// routing use this instead of searching the feed stream,
  /// whose first emissions are partial (per-query) and capped.
  Future<RequestModel?> getRequest(String id);

  Future<RequestModel> createRequest({
    required String ownerId,
    required String ownerName,
    required String title,
    required String description,
    required String offerCategory,
    String subcategory = '',
    String kind = 'request',
    required int validDays,
    String locationLabel = '',
    String countryCode = '',
    String city = '',
    double? latitude,
    double? longitude,
    String rewardNote = '',
    bool ownerVerified = false,
    int capacity = 1,
    DateTime? eventAt,
    bool repeatWeekly = false,
    String communityId = '',
    String communityName = '',

    /// 'public' | 'community'; null (default) means community-only
    /// when posting into a community, public otherwise.
    String? visibility,
  });

  Future<void> updateRequest(RequestModel request);
  Future<void> deleteRequest(String id);
  Future<void> setStatus(String id, String status);
  Future<void> setParticipants(String id, List<String> participants);
}