// Local-preferences schema guard + migration (pure, unit-tested).
//
// Data-continuity rule (docs/DATA_CONTINUITY.md): an update only
// ever *adds* preference keys with defaults; it never deletes or
// rewrites user choices, and a downgrade (stored schema newer than
// this build) leaves everything untouched.

/// Current local prefs schema. Bump when a migration step is added.
const int kPrefsSchemaVersion = 4;

const String kPrefsSchemaKey = 'prefs_schema';
const String kLanguageChosenKey = 'language_chosen';
const String kPresenceEnabledKey = 'presence_enabled';
const String kInstallHintDismissedKey = 'install_hint_dismissed';
const String kPendingReferralKey = 'pending_referral';

/// Result of [migratePrefs]: the full migrated map plus the keys
// that changed (so the caller writes back only those).
class PrefsMigration {
  final Map<String, Object?> values;
  final Set<String> changedKeys;
  const PrefsMigration(this.values, this.changedKeys);
}

/// Migrates a snapshot of SharedPreferences values to
// [kPrefsSchemaVersion]. [stored] is not mutated.
PrefsMigration migratePrefs(Map<String, Object?> stored) {
  final values = Map<String, Object?>.of(stored);
  final changed = <String>{};
  final schema = values[kPrefsSchemaKey];
  final storedSchema = schema is int ? schema : 1;

  // Downgrade guard: data written by a newer build is left exactly
  // as-is; this build reads what it understands and ignores the rest.
  if (storedSchema > kPrefsSchemaVersion) {
    return PrefsMigration(values, changed);
  }

  void setIfAbsent(String key, Object? value) {
    if (!values.containsKey(key)) {
      values[key] = value;
      changed.add(key);
    }
  }

  // An install that already finished onboarding, picked a language
  // or entered demo/real mode is an existing user: the first-launch
  // language screen (added 2026-12-26) must never be forced on them.
  final existingUser = values['onboarding_seen'] == true ||
      (values['language_code'] is String &&
          (values['language_code'] as String).isNotEmpty) ||
      values.containsKey('demo_mode');
  setIfAbsent(kLanguageChosenKey, existingUser);

  // Typing indicator + read receipts default on; the Settings
  // privacy toggle can turn them off (reciprocally).
  setIfAbsent(kPresenceEnabledKey, true);
  setIfAbsent(kInstallHintDismissedKey, false);

  if (storedSchema != kPrefsSchemaVersion) {
    values[kPrefsSchemaKey] = kPrefsSchemaVersion;
    changed.add(kPrefsSchemaKey);
  }
  return PrefsMigration(values, changed);
}
