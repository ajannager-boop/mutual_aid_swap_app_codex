import 'translation_status.dart';

Future<String?> webDetectLanguage(String text) async => null;
bool webCanDetectForTranslation() => false;

/// Non-web stub: mobile uses ML Kit instead.
Future<(String, String)?> webTranslate(String text, String targetCode) async =>
    null;

Future<((String, String)?, TranslationOutcome)> webTranslateDetailed(
        String text, String targetCode,
        {String? sourceCode}) async =>
    (null, TranslationOutcome.unavailable);

Future<Map<String, String>?> webTranslationAvailability(
        String targetCode) async =>
    null;

Future<bool> webPrepareTranslation(String targetCode) async => false;
