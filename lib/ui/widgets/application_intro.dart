import 'package:flutter/material.dart';
import '../../core/demo/demo_store.dart';
import '../../core/models/application_model.dart';
import '../../l10n/app_localizations.dart';
import 'translatable_text.dart';

/// Only substitute unchanged sample data. Free-form introductions always
/// follow the user's translation preference, even in a demo session.
String? sampleIntroduction(ApplicationModel app, AppLocalizations t) {
  if (app.requestId != 'demo-own') return null;
  return switch ((app.id, app.applicantId, app.intro)) {
    (
      'demo-app-pending',
      'seed-demo-7',
      'Merdivenim var, cumartesi öğleden sonra getirebilirim.'
    ) =>
      t.demoLadderSaturday,
    (
      'demo-app-pending2',
      'seed-demo-8',
      'Ik heb een uitschuifladder, zondag kan ook.'
    ) =>
      t.demoLadderSunday,
    (
      'demo-app-chatting',
      'seed-demo-5',
      'I have a tall ladder and a car, Saturday morning works.'
    ) =>
      t.demoLadderCar,
    _ => null,
  };
}

class ApplicationIntro extends StatelessWidget {
  const ApplicationIntro(
      {super.key,
      required this.application,
      required this.style,
      required this.muted});
  final ApplicationModel application;
  final TextStyle style;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final store = DemoStore.instance;
    final sample = store.demoMode
        ? sampleIntroduction(application, AppLocalizations.of(context)!)
        : null;
    if (sample != null || !store.translateMessages) {
      return Text(sample ?? application.intro, style: style);
    }
    return TranslatableText(
        original: application.intro, style: style, mutedColor: muted);
  }
}
