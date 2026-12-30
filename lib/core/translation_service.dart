import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_mlkit_language_id/google_mlkit_language_id.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'locale_provider.dart';
import 'lru_cache.dart';
import 'online_status.dart';
import 'translation_status.dart';
import 'web_translator.dart';

class TranslationResult {
  final String text;
  final String sourceLanguage;
  const TranslationResult(this.text, this.sourceLanguage);
}

/// A translation attempt: the result (when translated) plus why it
/// ended that way, so the UI can show offline/unavailable/retry
/// states only when they are real.
class TranslationAttempt {
  final TranslationResult? result;
  final TranslationOutcome outcome;
  const TranslationAttempt(this.result, this.outcome);
}

/// On-device chat translation via ML Kit.
///
/// Messages never leave the phone: language identification and
/// translation run locally, language models (~30 MB each) download
/// once per language. On the PWA, Chrome's built-in Translator API
/// does the same on-device where available; other browsers show the
/// original text. Results are cached per session so scrolling a
/// thread does not re-translate.
///
/// Download/offline/unavailable state is published through
/// [TranslationStatusCenter] for the inline hints and Settings.
abstract final class TranslationService {
  static final _cache = LruCache<String, TranslationResult>(
    maxEntries: 300,
    maxBytes: 512 * 1024,
    sizeOf: (r) => r.text.length * 2,
  );
  static final Map<String, Future<TranslationAttempt>> _inFlight = {};

  static Future<TranslationResult?> translateTo(
          String text, String targetCode) async =>
      (await translateDetailed(text, targetCode)).result;

  static Future<TranslationAttempt> translateDetailed(
      String text, String targetCode,
      {String? sourceCode}) {
    if (sourceCode == targetCode) {
      return Future.value(
          const TranslationAttempt(null, TranslationOutcome.sameLanguage));
    }
    final trimmed = text.trim();
    if (trimmed.length < 2 || !trimmed.contains(RegExp(r'[A-Za-zÀ-ÿ]'))) {
      return Future.value(
          const TranslationAttempt(null, TranslationOutcome.skipped));
    }
    final key = '$targetCode\n$trimmed';
    if (_cache.containsKey(key)) {
      return Future.value(
          TranslationAttempt(_cache.get(key), TranslationOutcome.translated));
    }
    return _inFlight.putIfAbsent(key, () async {
      try {
        final attempt = kIsWeb
            ? await _webAttempt(trimmed, targetCode, sourceCode)
                .timeout(const Duration(seconds: 90))
            : await _translate(trimmed, targetCode)
                .timeout(const Duration(seconds: 90));
        // Never cache failures: a transient model-download error
        // (web) would otherwise pin the original text for the whole
        // session and defeat widget retries (2026-12-25, German
        // listing stuck untranslated in English UI).
        if (attempt.result != null) _cache.put(key, attempt.result!);
        return attempt;
      } catch (_) {
        final online = await _online();
        TranslationStatusCenter.set(TranslationStatus(
            online ? TranslationPhase.failed : TranslationPhase.offline));
        return TranslationAttempt(null,
            online ? TranslationOutcome.failed : TranslationOutcome.offline);
      } finally {
        _inFlight.remove(key);
      }
    });
  }

  static Future<TranslationAttempt> _webAttempt(
      String text, String targetCode, String? sourceCode) async {
    final (pair, outcome) =
        await webTranslateDetailed(text, targetCode, sourceCode: sourceCode);
    return TranslationAttempt(
        pair == null ? null : TranslationResult(pair.$1, pair.$2), outcome);
  }

  /// Already-translated text for [text] in [targetCode], or null
  /// when it has not been translated this session. Lets search
  /// match the translated wording the user actually sees on cards
  /// without triggering new translations while typing.
  static String? cachedTranslation(String text, String targetCode) =>
      _cache.get('$targetCode\n${text.trim()}')?.text;

  /// Test hook: current cache occupancy.
  static int get cacheSizeForTest => _cache.length;

  // Connectivity checks are cached briefly: a feed of cards must
  // not fire a DNS lookup per listing.
  static DateTime? _onlineCheckedAt;
  static bool _onlineCached = true;

  static Future<bool> _online() async {
    final now = DateTime.now();
    if (_onlineCheckedAt != null &&
        now.difference(_onlineCheckedAt!) < const Duration(seconds: 10)) {
      return _onlineCached;
    }
    _onlineCached = await isOnline();
    _onlineCheckedAt = now;
    return _onlineCached;
  }

  /// Per-language model state for the Settings card, translating
  /// into [targetCode]. Also refreshes the shared status phase
  /// (ready / offline / unavailable) from what it finds.
  static Future<List<LanguageModelStatus>> modelStatuses(
      String targetCode) async {
    if (kIsWeb) {
      final availability = await webTranslationAvailability(targetCode);
      if (availability == null) {
        TranslationStatusCenter.set(
            const TranslationStatus(TranslationPhase.unavailable));
        return [
          for (final code in supportedLanguageCodes)
            LanguageModelStatus(code, ModelState.unavailable),
        ];
      }
      final statuses = [
        for (final code in supportedLanguageCodes)
          LanguageModelStatus(
            code,
            switch (availability[code]) {
              'available' || 'readily' => ModelState.available,
              'downloadable' || 'after-download' => ModelState.downloadable,
              'downloading' => ModelState.downloading,
              _ => ModelState.unavailable,
            },
          ),
      ];
      await _publishSummary(statuses, targetCode);
      return statuses;
    }
    final manager = OnDeviceTranslatorModelManager();
    final statuses = <LanguageModelStatus>[];
    for (final code in supportedLanguageCodes) {
      var downloaded = false;
      try {
        downloaded = await manager.isModelDownloaded(code);
      } catch (_) {}
      final downloading = TranslationStatusCenter.current.phase ==
              TranslationPhase.downloading &&
          TranslationStatusCenter.current.languageCode == code;
      statuses.add(LanguageModelStatus(
        code,
        downloading
            ? ModelState.downloading
            : downloaded
                ? ModelState.downloaded
                : ModelState.notDownloaded,
      ));
    }
    await _publishSummary(statuses, targetCode);
    return statuses;
  }

  static Future<void> _publishSummary(
      List<LanguageModelStatus> statuses, String targetCode) async {
    // Never overwrite an in-progress download status.
    if (TranslationStatusCenter.current.phase == TranslationPhase.downloading) {
      return;
    }
    final targetReady = statuses.any((s) =>
        s.code == targetCode &&
        (s.state == ModelState.downloaded || s.state == ModelState.available));
    if (targetReady) {
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.ready));
    } else if (!await _online()) {
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.offline));
    } else if (TranslationStatusCenter.current.phase ==
            TranslationPhase.offline ||
        TranslationStatusCenter.current.phase == TranslationPhase.failed) {
      TranslationStatusCenter.set(TranslationStatus.idle);
    }
  }

  /// Downloads the model for [code] (mobile) or prepares the
  /// browser translators into [code] (web). Used by the Settings
  /// download/retry button; publishes downloading/offline/failed/
  /// ready through [TranslationStatusCenter].
  static Future<bool> downloadModel(String code) async {
    if (kIsWeb) return webPrepareTranslation(code);
    final manager = OnDeviceTranslatorModelManager();
    try {
      if (await manager.isModelDownloaded(code)) {
        TranslationStatusCenter.set(
            const TranslationStatus(TranslationPhase.ready));
        return true;
      }
    } catch (_) {}
    if (!await _online()) {
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.offline));
      return false;
    }
    TranslationStatusCenter.downloading(code);
    var ok = false;
    try {
      ok = await manager.downloadModel(code, isWifiRequired: false);
    } catch (_) {
      ok = false;
    }
    if (ok) {
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.ready));
    } else {
      TranslationStatusCenter.set(TranslationStatus(await _online()
          ? TranslationPhase.failed
          : TranslationPhase.offline));
    }
    return ok;
  }

  static TranslateLanguage? _language(String code) {
    for (final lang in TranslateLanguage.values) {
      if (lang.bcpCode == code) return lang;
    }
    return null;
  }

  static Future<TranslationAttempt> _translate(
      String text, String targetCode) async {
    final target = _language(targetCode);
    if (target == null) {
      return const TranslationAttempt(null, TranslationOutcome.unavailable);
    }
    final identifier = LanguageIdentifier(confidenceThreshold: 0.5);
    String sourceCode;
    try {
      sourceCode = await identifier.identifyLanguage(text);
    } finally {
      await identifier.close();
    }
    if (sourceCode == 'und') {
      return const TranslationAttempt(null, TranslationOutcome.undetected);
    }
    if (sourceCode == targetCode) {
      return const TranslationAttempt(null, TranslationOutcome.sameLanguage);
    }
    final source = _language(sourceCode);
    if (source == null) {
      return const TranslationAttempt(null, TranslationOutcome.unavailable);
    }
    final manager = OnDeviceTranslatorModelManager();
    for (final lang in [source, target]) {
      if (!await manager.isModelDownloaded(lang.bcpCode)) {
        if (!await _online()) {
          TranslationStatusCenter.set(
              const TranslationStatus(TranslationPhase.offline));
          return const TranslationAttempt(null, TranslationOutcome.offline);
        }
        TranslationStatusCenter.downloading(lang.bcpCode);
        var ok = false;
        try {
          ok = await manager.downloadModel(lang.bcpCode, isWifiRequired: false);
        } catch (_) {
          ok = false;
        }
        if (!ok) {
          final online = await _online();
          TranslationStatusCenter.set(TranslationStatus(
              online ? TranslationPhase.failed : TranslationPhase.offline));
          return TranslationAttempt(null,
              online ? TranslationOutcome.failed : TranslationOutcome.offline);
        }
      }
    }
    TranslationStatusCenter.set(
        const TranslationStatus(TranslationPhase.translating));
    final translator =
        OnDeviceTranslator(sourceLanguage: source, targetLanguage: target);
    try {
      final translated = await translator.translateText(text);
      if (translated.trim().isEmpty || translated.trim() == text) {
        return const TranslationAttempt(null, TranslationOutcome.undetected);
      }
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.ready));
      return TranslationAttempt(TranslationResult(translated, sourceCode),
          TranslationOutcome.translated);
    } finally {
      await translator.close();
    }
  }
}
