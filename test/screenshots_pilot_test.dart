// Temporary screenshot harness for the pilot package (goldens are
// captured on Windows and not kept in the repo).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/places.dart';
import 'package:mutual_aid_swap_app/core/theme/app_theme.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/communities_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/community_chat_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/community_detail_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/invite_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/place_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await DemoStore.instance.init();
    DemoStore.instance.setDemoMode(true);
    DemoStore.instance.translateMessages = false;
  });

  Future<void> shot(WidgetTester tester, Widget home, String name) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(home));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  testWidgets('communities + pilot template', (tester) async {
    await shot(tester, const CommunitiesScreen(), 'pilot-communities');
  });

  testWidgets('community detail (leader: queue + invite)', (tester) async {
    await shot(
        tester,
        const CommunityDetailScreen(communityId: 'demo-community-strijp'),
        'pilot-community-detail');
  });

  testWidgets('community chat pinned', (tester) async {
    final c = DemoStore.instance.communityById('demo-community-strijp')!;
    await shot(tester, CommunityChatScreen(community: c), 'pilot-community-chat');
  });

  testWidgets('qr poster', (tester) async {
    final c = DemoStore.instance.communityById('demo-community-strijp')!;
    await shot(
        tester,
        CommunityPosterScreen(community: c, inviteCode: 'STRP-DEMO-26'),
        'pilot-qr-poster');
  });

  testWidgets('place picker generic street', (tester) async {
    await shot(
        tester,
        Scaffold(
          appBar: AppBar(title: const Text('Your area')),
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: PlacePicker(
              initialPlace: placeFromStored(
                city: 'Eindhoven',
                countryCode: 'NL',
                latitude: 51.445,
                longitude: 5.46,
                label: 'Kerkstraat, Eindhoven',
              ),
              onChanged: (_) {},
            ),
          ),
        ),
        'pilot-place-picker');
  });
}
