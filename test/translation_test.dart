import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/translation_service.dart';
import 'package:mutual_aid_swap_app/core/translation_status.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';

void main() {
  group('TranslationService guards', () {
    test('same-language chat is skipped before starting any translator',
        () async {
      for (final code in ['tr', 'en', 'nl', 'de']) {
        final attempt = await TranslationService.translateDetailed(
            'Some example content', code,
            sourceCode: code);
        expect(attempt.outcome, TranslationOutcome.sameLanguage);
        expect(attempt.result, isNull);
      }
    });

    test('only known demo messages have an explicit language', () {
      expect(demoMessageLanguage('demo-msg-0'), 'tr');
      expect(demoMessageLanguage('demo-msg-3'), 'tr');
      expect(demoMessageLanguage('demo-gm-2'), 'en');
      expect(demoMessageLanguage('demo-cmsg-pin'), 'en');
      expect(demoMessageLanguage('demo-msg-new'), isNull);
      expect(demoMessageLanguage('regular-message'), isNull);
    });
    test('very short text is never translated', () async {
      expect(await TranslationService.translateTo('a', 'en'), isNull);
      expect(await TranslationService.translateTo(' ', 'en'), isNull);
    });

    test('non-linguistic text is never translated', () async {
      expect(await TranslationService.translateTo('12345', 'en'), isNull);
      expect(await TranslationService.translateTo('👍👍', 'tr'), isNull);
      expect(await TranslationService.translateTo('€ 25,-', 'nl'), isNull);
    });
  });
}
