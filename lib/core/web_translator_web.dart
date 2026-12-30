import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'locale_provider.dart';
import 'lru_cache.dart';
import 'online_status.dart';
import 'translation_status.dart';

/// PWA translation via Chrome's built-in Translator + Language
/// Detector APIs (desktop Chrome/Edge). Fully on-device, no server,
/// no key. Browsers without the API (Safari, Firefox, Android Chrome
/// for now) return null and the original text is shown.
final Map<String, JSObject> _translators = {};
final Map<String, Future<JSObject?>> _translatorCreations = {};
JSObject? _detector;
Future<JSObject?>? _creatingDetector;
final _languages = LruCache<String, String>(maxEntries: 160);
final _pendingDetection = <String, Future<String?>>{};

JSObject _options(Map<String, String> values) {
  final obj = JSObject();
  values.forEach((k, v) => obj.setProperty(k.toJS, v.toJS));
  return obj;
}

Future<JSAny?> _await(JSAny? value) async =>
    value is JSPromise ? await value.toDart : value;

String? _string(JSAny? value) => value is JSString ? value.toDart : null;

/// Chrome requires transient user activation to download a
/// translation/language model. Listings render on page load, before
/// any gesture, so create() silently failed and originals stayed
/// (reported 2026-12-25: Turkish UI, English listing untranslated).
/// Wait for the first pointer/key interaction, then proceed; the
/// pending translations resolve right after the user's first tap.
bool _hasBeenActive() {
  try {
    final nav = globalContext.getProperty('navigator'.toJS);
    if (nav is JSObject) {
      final ua = nav.getProperty('userActivation'.toJS);
      if (ua is JSObject) {
        final active = ua.getProperty('hasBeenActive'.toJS);
        if (active is JSBoolean && active.toDart) return true;
      }
    }
  } catch (_) {}
  return false;
}

Future<void> _waitForActivation() async {
  // Poll hasBeenActive instead of listening for pointerdown on
  // document: the listener version never fired through Flutter's
  // glass pane, so first-load translations stayed pending until a
  // language change rebuilt the widgets after the user had already
  // clicked through Profile (reported 2026-12-25). Polling sees the
  // first tap anywhere and releases every pending translation.
  // Cap the wait so a never-touched page does not hold futures
  // forever; widget retries re-enter and wait again.
  for (var i = 0; i < 750; i++) {
    if (_hasBeenActive()) return;
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }
}

bool webCanDetectForTranslation() =>
    globalContext.getProperty('Translator'.toJS) is JSObject &&
    globalContext.getProperty('LanguageDetector'.toJS) is JSObject;

Future<String?> webDetectLanguage(String text) {
  final key = text.trim();
  final cached = _languages.get(key);
  if (cached != null) return Future.value(cached);
  return _pendingDetection.putIfAbsent(key, () async {
    try {
      final source =
          await _detectLanguage(key).timeout(const Duration(seconds: 15));
      final code = source?.toLowerCase().split('-').first;
      if (code != null && code != 'und' && key.length <= 2048) {
        _languages.put(key, code);
      }
      return code;
    } finally {
      _pendingDetection.remove(key);
    }
  });
}

Future<JSObject?> _createDetector(JSObject factory) async {
  try {
    String? availability;
    try {
      availability =
          _string(await _await(factory.callMethod('availability'.toJS)));
    } catch (_) {}
    if (availability == 'unavailable') return null;
    if (availability != 'available' && availability != 'readily') {
      await _waitForActivation();
    }
    return await _await(factory.callMethod('create'.toJS)) as JSObject?;
  } finally {
    _creatingDetector = null;
  }
}

Future<String?> _detectLanguage(String text) async {
  final factory = globalContext.getProperty('LanguageDetector'.toJS);
  if (factory == null || factory.isUndefinedOrNull) return null;
  _detector ??=
      await (_creatingDetector ??= _createDetector(factory as JSObject));
  if (_detector == null) return null;
  final results = await _await(_detector!.callMethod('detect'.toJS, text.toJS));
  if (results is! JSArray || results.length == 0) return null;
  final first = results[0];
  if (first is! JSObject) return null;
  final confidence = first.getProperty('confidence'.toJS);
  if (confidence is JSNumber && confidence.toDartDouble < 0.5) return null;
  return _string(first.getProperty('detectedLanguage'.toJS));
}

Future<JSObject?> _createTranslator(
    JSObject factory, String source, String targetCode) async {
  final options =
      _options({'sourceLanguage': source, 'targetLanguage': targetCode});
  // Chrome reports model download progress through a monitor
  // callback; surface it in the shared translation status so the
  // inline hint and Settings can show a real percentage.
  void onProgress(JSAny? event) {
    try {
      if (event is JSObject) {
        final loaded = event.getProperty('loaded'.toJS);
        if (loaded is JSNumber) {
          TranslationStatusCenter.downloading(targetCode,
              progress: loaded.toDartDouble.clamp(0.0, 1.0));
        }
      }
    } catch (_) {}
  }

  void monitor(JSAny? m) {
    try {
      if (m is JSObject) {
        m.callMethod(
            'addEventListener'.toJS, 'downloadprogress'.toJS, onProgress.toJS);
      }
    } catch (_) {}
  }

  options.setProperty('monitor'.toJS, monitor.toJS);
  final availability =
      _string(await _await(factory.callMethod('availability'.toJS, options)));
  if (availability == null ||
      availability == 'unavailable' ||
      availability == 'no') {
    return null;
  }
  if (availability != 'available' && availability != 'readily') {
    // downloadable / downloading / after-download: model fetch
    // needs a user gesture first.
    TranslationStatusCenter.downloading(targetCode);
    await _waitForActivation();
  }
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      final created =
          await _await(factory.callMethod('create'.toJS, options)) as JSObject?;
      if (created != null) {
        TranslationStatusCenter.set(
            const TranslationStatus(TranslationPhase.ready));
        return created;
      }
    } catch (_) {
      // Model download can fail transiently while other pairs fetch.
    }
    await Future<void>.delayed(const Duration(seconds: 3));
  }
  TranslationStatusCenter.set(TranslationStatus(
      await isOnline() ? TranslationPhase.failed : TranslationPhase.offline));
  return null;
}

/// Availability of translating each supported language into
/// [targetCode] in this browser, for the Settings status card.
/// Returns null when the Translator API itself is missing
/// (Safari/Firefox/Android Chrome): translation is unavailable.
Future<Map<String, String>?> webTranslationAvailability(
    String targetCode) async {
  try {
    final factory = globalContext.getProperty('Translator'.toJS);
    if (factory == null || factory.isUndefinedOrNull) return null;
    final result = <String, String>{};
    for (final source in supportedLanguageCodes) {
      if (source == targetCode) {
        result[source] = 'available';
        continue;
      }
      // Direct pair, or the English pivot the translator falls
      // back to (tr>nl works via tr>en + en>nl).
      var availability = _string(await _await((factory as JSObject).callMethod(
          'availability'.toJS,
          _options({'sourceLanguage': source, 'targetLanguage': targetCode}))));
      if ((availability == null ||
              availability == 'unavailable' ||
              availability == 'no') &&
          source != 'en' &&
          targetCode != 'en') {
        final toEnglish = _string(await _await(factory.callMethod(
            'availability'.toJS,
            _options({'sourceLanguage': source, 'targetLanguage': 'en'}))));
        final fromEnglish = _string(await _await(factory.callMethod(
            'availability'.toJS,
            _options({'sourceLanguage': 'en', 'targetLanguage': targetCode}))));
        bool usable(String? a) => a != null && a != 'unavailable' && a != 'no';
        if (usable(toEnglish) && usable(fromEnglish)) {
          availability = (toEnglish == 'available' || toEnglish == 'readily') &&
                  (fromEnglish == 'available' || fromEnglish == 'readily')
              ? 'available'
              : 'downloadable';
        }
      }
      result[source] = availability ?? 'unavailable';
    }
    return result;
  } catch (_) {
    return null;
  }
}

/// Downloads/prepares the models needed to translate into
/// [targetCode] (direct pairs plus the English pivot legs).
/// Called from a Settings button, so user activation is present.
/// Returns true when at least one pair is ready.
Future<bool> webPrepareTranslation(String targetCode) async {
  try {
    final factory = globalContext.getProperty('Translator'.toJS);
    if (factory == null || factory.isUndefinedOrNull) {
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.unavailable));
      return false;
    }
    if (!await isOnline()) {
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.offline));
      return false;
    }
    var ready = false;
    final pairs = <(String, String)>{
      for (final source in supportedLanguageCodes)
        if (source != targetCode) (source, targetCode),
      if (targetCode != 'en') ('en', targetCode),
      for (final source in supportedLanguageCodes)
        if (source != 'en' && source != targetCode) (source, 'en'),
    };
    for (final pair in pairs) {
      final key = '${pair.$1}>${pair.$2}';
      if (_translators.containsKey(key)) {
        ready = true;
        continue;
      }
      final created = await (_translatorCreations[key] ??=
          _createTranslator(factory as JSObject, pair.$1, pair.$2));
      if (created != null) {
        _translators[key] = created;
        ready = true;
      } else {
        _translatorCreations.remove(key);
      }
    }
    if (ready) {
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.ready));
    }
    return ready;
  } catch (_) {
    TranslationStatusCenter.set(TranslationStatus(
        await isOnline() ? TranslationPhase.failed : TranslationPhase.offline));
    return false;
  }
}

bool _diagDone = false;

/// Hidden support diagnostic: open the PWA with ?tdiag=1 to see which
/// Chrome Translator language pairs this browser actually supports
/// (nl/de cards stayed untranslated while tr worked, 2026-12-25,
/// and DevTools was unreachable in the automated session).
Future<void> _maybeRunDiag() async {
  if (_diagDone) return;
  _diagDone = true;
  try {
    // Uri.base follows the <base href="/"> tag and drops the query;
    // read window.location.search directly.
    final flag = globalContext.getProperty('__tdiag'.toJS);
    if (flag is! JSBoolean || !flag.toDart) return;
    final lines = <String>['Translator diag'];
    final factory = globalContext.getProperty('Translator'.toJS);
    lines.add(
        'Translator: ${factory == null || factory.isUndefinedOrNull ? 'missing' : 'present'}');
    if (factory is JSObject) {
      for (final pair in [
        ('nl', 'en'),
        ('de', 'en'),
        ('tr', 'en'),
        ('en', 'tr'),
        ('en', 'nl'),
        ('en', 'de'),
        ('tr', 'nl'),
        ('tr', 'de'),
        ('nl', 'tr'),
        ('de', 'tr'),
      ]) {
        try {
          final a = _string(await _await(factory.callMethod(
              'availability'.toJS,
              _options(
                  {'sourceLanguage': pair.$1, 'targetLanguage': pair.$2}))));
          lines.add('${pair.$1}>${pair.$2}: $a');
        } catch (e) {
          lines.add('${pair.$1}>${pair.$2}: ERROR $e');
        }
      }
    }
    final doc = globalContext.getProperty('document'.toJS) as JSObject;
    final div = doc.callMethod('createElement'.toJS, 'pre'.toJS) as JSObject;
    div.setProperty('textContent'.toJS, lines.join('\n').toJS);
    div.setProperty(
        'style'.toJS,
        ('position:fixed;inset:auto 8px 8px 8px;z-index:99999;'
                'background:#111;color:#0f0;padding:12px;'
                'font:13px monospace;white-space:pre-wrap;'
                'border-radius:8px;max-height:60vh;overflow:auto')
            .toJS);
    (doc.getProperty('body'.toJS) as JSObject)
        .callMethod('appendChild'.toJS, div);
    for (final sample in [
      'Boodschappen voor mijn moeder',
      'Hilfe beim Streichen angeboten',
      'Ev yemekleri paylaşıyorum',
    ]) {
      try {
        lines.add('detect "$sample" -> ${await _detectLanguage(sample)}');
      } catch (e) {
        lines.add('detect "$sample" -> ERROR $e');
      }
      div.setProperty('textContent'.toJS, lines.join('\n').toJS);
    }
  } catch (_) {}
}

Future<String?> _translatePair(
    JSObject factory, String text, String source, String target) async {
  final key = '$source>$target';
  var translator = _translators[key];
  if (translator == null) {
    // Many cards translate at once; share one creation per pair so
    // concurrent model downloads don't race each other.
    translator = await (_translatorCreations[key] ??=
        _createTranslator(factory, source, target));
    if (translator == null) {
      _translatorCreations.remove(key);
      return null;
    }
    _translators[key] = translator;
  }
  final translated =
      _string(await _await(translator.callMethod('translate'.toJS, text.toJS)));
  if (translated == null ||
      translated.trim().isEmpty ||
      translated.trim() == text.trim()) {
    return null;
  }
  return translated;
}

Future<(String, String)?> webTranslate(String text, String targetCode) async =>
    (await webTranslateDetailed(text, targetCode)).$1;

/// Like [webTranslate], but also reports why it produced nothing,
/// so the UI can show offline/unavailable/retry states only when
/// they are real (never for same-language text).
Future<((String, String)?, TranslationOutcome)> webTranslateDetailed(
    String text, String targetCode,
    {String? sourceCode}) async {
  unawaited(_maybeRunDiag());
  try {
    final factory = globalContext.getProperty('Translator'.toJS);
    if (factory == null || factory.isUndefinedOrNull) {
      TranslationStatusCenter.set(
          const TranslationStatus(TranslationPhase.unavailable));
      return (null, TranslationOutcome.unavailable);
    }
    final source = sourceCode ?? await webDetectLanguage(text);
    if (source == null || source == 'und') {
      return (null, TranslationOutcome.undetected);
    }
    if (source == targetCode) {
      return (null, TranslationOutcome.sameLanguage);
    }
    final direct =
        await _translatePair(factory as JSObject, text, source, targetCode);
    if (direct != null) {
      return ((direct, source), TranslationOutcome.translated);
    }
    // Chrome's pair coverage is English-centric: tr>en and en>nl/de
    // work, but tr>nl and tr>de do not (reported 2026-12-25: Dutch/
    // German UI left Turkish listings untranslated while other
    // languages translated). Pivot through English, like ML Kit
    // does on Android.
    if (source != 'en' && targetCode != 'en') {
      final viaEnglish = await _translatePair(factory, text, source, 'en');
      if (viaEnglish != null) {
        final pivoted =
            await _translatePair(factory, viaEnglish, 'en', targetCode);
        if (pivoted != null) {
          return ((pivoted, source), TranslationOutcome.translated);
        }
      }
    }
    final online = await isOnline();
    TranslationStatusCenter.set(TranslationStatus(
        online ? TranslationPhase.unavailable : TranslationPhase.offline));
    return (
      null,
      online ? TranslationOutcome.unavailable : TranslationOutcome.offline
    );
  } catch (_) {
    final online = await isOnline();
    TranslationStatusCenter.set(TranslationStatus(
        online ? TranslationPhase.failed : TranslationPhase.offline));
    return (
      null,
      online ? TranslationOutcome.failed : TranslationOutcome.offline
    );
  }
}
