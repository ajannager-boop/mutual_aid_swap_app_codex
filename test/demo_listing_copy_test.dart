import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/demo_listing_copy.dart';
import 'package:mutual_aid_swap_app/core/listing_discovery.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Dutch demo listings have local copy without replacing edits', () async {
    SharedPreferences.setMockInitialValues({'demo_mode': true});
    final store = DemoStore.instance;
    await store.init();
    expect(store.requests.length, greaterThanOrEqualTo(13));
    for (final locale in AppLocalizations.supportedLocales) {
      final t = await AppLocalizations.delegate.load(locale);
      for (final r in store.requests) {
        expect(r.countryCode, 'NL', reason: r.id);
        final copy = demoListingCopy(r, t);
        expect(copy, isNotNull, reason: '${r.id} in $locale');
        expect(copy!.title, isNotEmpty);
        expect(copy.body, isNotEmpty);
        if (locale.languageCode == 'tr' && r.id == 'demo-1') {
          expect(listingMatchesQuery(r, 'koltuk', translatedTitle: copy.title),
              isTrue);
        }
        expect(demoListingCopy(r.copyWith(description: 'Edited'), t), isNull);
        expect(demoListingCopy(r.copyWith(title: 'Edited'), t), isNull);
      }
    }
  });
}
