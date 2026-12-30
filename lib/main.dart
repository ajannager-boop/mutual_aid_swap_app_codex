import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mutual_aid_swap_app/core/deep_link.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/locale_provider.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/core/app_check_config.dart';
import 'package:mutual_aid_swap_app/core/firebase_options.dart';
import 'package:mutual_aid_swap_app/core/theme/app_theme.dart';
import 'package:mutual_aid_swap_app/core/theme/theme_provider.dart';
import 'package:mutual_aid_swap_app/ui/screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Last-resort visibility: uncaught framework/async errors are
  // logged instead of vanishing (no crash service yet), and a
  // broken subtree shows a calm placeholder instead of red/grey.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    debugPrint('Uncaught async error: $error');
    return true;
  };
  // Calm placeholder, but not a dead end: when this subtree sits
  // inside a Navigator, offer a way back instead of only the icon
  // (2026-12-27: a whole-screen crash left no exit but reload).
  ErrorWidget.builder = (details) => Material(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Builder(
              builder: (context) {
                final navigator = Navigator.maybeOf(context);
                final canGoBack = navigator?.canPop() ?? false;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.heart_broken_outlined, size: 40),
                    if (canGoBack) ...[
                      const SizedBox(height: 16),
                      IconButton.filledTonal(
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => navigator!.maybePop(),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      );
  // Placeholder config ile Firebase başlatmak Android'de açılışı kilitliyor;
  // gerçek config girilene kadar demo modunda açılır. Gerçek config'te bile
  // başlatma takılırsa uygulama yine açılsın diye zaman aşımı var.
  final firebaseOptions = DefaultFirebaseOptions.currentPlatform;
  if (!firebaseOptions.apiKey.contains('PLACEHOLDER')) {
    try {
      // Android reads its config from google-services.json; passing
      // explicit options there can stall startup, so only web (and
      // other platforms) pass options explicitly.
      await (kIsWeb
              ? Firebase.initializeApp(options: firebaseOptions)
              : Firebase.initializeApp())
          .timeout(const Duration(seconds: 8));
      debugPrint('Firebase initialized for ${firebaseOptions.projectId}');
      await _activateAppCheck();
    } catch (e) {
      debugPrint('Firebase init failed, demo fallback: $e');
    }
  }
  await DemoStore.instance.init();
  // Park any ?listing=<id> share link; Home opens it after load.
  await DeepLink.captureInitial();
  runApp(const ProviderScope(child: MyApp()));
}

/// App Check attests that requests come from our real app builds.
/// Activation failures must never block startup (demo/offline use),
/// and enforcement stays off in the console until token metrics are
/// verified for Android (Play Integrity + debug allowlist) and web
/// (reCAPTCHA Enterprise site key in [AppCheckConfig]).
Future<void> _activateAppCheck() async {
  try {
    await FirebaseAppCheck.instance
        .activate(
          androidProvider: kDebugMode
              ? AndroidProvider.debug
              : AndroidProvider.playIntegrity,
          appleProvider:
              kDebugMode ? AppleProvider.debug : AppleProvider.appAttest,
          webProvider: AppCheckConfig.recaptchaEnterpriseSiteKey.isEmpty
              ? null
              : ReCaptchaEnterpriseProvider(
                  AppCheckConfig.recaptchaEnterpriseSiteKey),
        )
        .timeout(const Duration(seconds: 8));
    final token = await FirebaseAppCheck.instance
        .getToken()
        .timeout(const Duration(seconds: 8));
    debugPrint(
        'App Check active, token ${token == null ? 'missing' : 'received'}');
  } catch (e) {
    debugPrint('App Check activation failed (continuing): $e');
  }
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  late final Widget _start =
      kIsWeb ? initialDestination() : const SplashScreen();
  // Theme/locale/demo providers seed themselves from DemoStore.
  // Mutating them here in initState crashed splash navigation on
  // every launch with a persisted dark theme (2026-12-25).

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    return MaterialApp(
      title: 'Elver — Lend a hand, nearby',
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: mode,
      home: _start,
    );
  }
}
