import '../../l10n/app_localizations.dart';
import '../model_parse.dart';

/// Preset warning reasons (stable codes; labels are localized).
/// Mirrored in firestore.rules — keep both lists in sync.
const List<String> kWarningReasons = [
  'spam',
  'inappropriate',
  'safety',
  'misleading',
  'no_show',
  'other',
];

/// One admin warning to a user, stored at
/// users/{uid}/warnings/{id}. Rules: admins create/read/delete,
/// the warned user reads their own; nobody else sees them, and
/// the count is shown only in moderation / admin profile views.
class WarningEntry {
  final String id;
  final String userId;
  final String adminId;
  final String reason; // one of kWarningReasons
  final String note;
  final String reportId;
  final String listingId;
  final DateTime? createdAt;

  const WarningEntry({
    required this.id,
    required this.userId,
    required this.adminId,
    required this.reason,
    this.note = '',
    this.reportId = '',
    this.listingId = '',
    this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': userId,
        'adminId': adminId,
        'reason': reason,
        'note': note,
        'reportId': reportId,
        'listingId': listingId,
        'createdAt': createdAt?.toIso8601String() ?? '',
      };

  factory WarningEntry.fromJson(Map<String, dynamic> json,
      {String? id, String userId = ''}) {
    return WarningEntry(
      id: id ?? parseString(json['id']),
      userId: userId.isNotEmpty ? userId : parseString(json['userId']),
      adminId: parseString(json['adminId']),
      reason: parseString(json['reason'], 'other'),
      note: parseString(json['note']),
      reportId: parseString(json['reportId']),
      listingId: parseString(json['listingId']),
      createdAt: json['createdAt'] is DateTime
          ? json['createdAt'] as DateTime
          : DateTime.tryParse(parseString(json['createdAt'])),
    );
  }
}

/// Localized label for a preset warning reason code.
String warningReasonLabel(AppLocalizations l10n, String reason) =>
    switch (reason) {
      'spam' => l10n.warnReasonSpam,
      'inappropriate' => l10n.warnReasonInappropriate,
      'safety' => l10n.warnReasonSafety,
      'misleading' => l10n.warnReasonMisleading,
      'no_show' => l10n.warnReasonNoShow,
      _ => l10n.warnReasonOther,
    };
