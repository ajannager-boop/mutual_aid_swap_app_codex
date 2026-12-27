// Tolerant parsing for stored documents (Firestore + local JSON).
//
// Data-continuity rule (docs/DATA_CONTINUITY.md): a document written
// by any older app version must parse in every newer version.
// These helpers therefore never throw: missing, null or
// wrong-typed values fall back to safe defaults, and legacy shapes
// (numbers stored as strings, single value instead of a list,
// Firestore Timestamps instead of ISO strings) are accepted.

String parseString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  return value.toString();
}

bool parseBool(dynamic value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final v = value.trim().toLowerCase();
    if (v == 'true' || v == '1') return true;
    if (v == 'false' || v == '0') return false;
  }
  return fallback;
}

int parseInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

double parseDouble(dynamic value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim()) ?? fallback;
  return fallback;
}

double? parseDoubleOrNull(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

/// Accepts a list of anything, a single scalar (legacy), or null.
List<String> parseStringList(dynamic value) {
  // Fail-closed for id lists (participants/memberIds/moderatorIds):
  // null or non-string entries must never become a fake uid such
  // as "null", blanks are dropped and duplicates collapse (a
  // duplicated participant would otherwise eat capacity and a
  // duplicated member would inflate the member count).
  if (value is List) {
    final seen = <String>{};
    return [
      for (final e in value)
        if (e is String && e.trim().isNotEmpty && seen.add(e.trim()))
          e.trim(),
    ];
  }
  if (value is String && value.trim().isNotEmpty) return [value.trim()];
  return const [];
}

/// Accepts ISO strings, epoch millis (int), DateTime, and Firestore
// Timestamp (duck-typed via toDate so models stay Firebase-free).
DateTime? parseDateOrNull(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is int) {
    // Epoch millis; reject implausible values instead of inventing
    // a date in 1970 for small ints that meant something else.
    if (value < 946684800000) return null; // before 2000-01-01
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
  if (value is String) return DateTime.tryParse(value.trim());
  try {
    final dynamic dyn = value;
    final result = dyn.toDate();
    if (result is DateTime) return result;
  } catch (_) {
    // Not a Timestamp-like value.
  }
  return null;
}

DateTime parseDate(dynamic value, {DateTime? fallback}) =>
    parseDateOrNull(value) ?? fallback ?? DateTime.now();
