import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../core/open_external.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/elver_feed.dart';
import '../widgets/section_page.dart';
import 'feedback_screen.dart';

void showHelpPage(BuildContext context, {bool privacy = false}) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => HelpScreen(privacy: privacy),
  ));
}

Uri documentUrl(Uri base, String language, {bool safety = false}) => base
    .resolve(safety ? '/child-safety.html' : '/privacy.html')
    .replace(fragment: language == 'tr' ? 'tr' : 'en');

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key, this.privacy = false});
  final bool privacy;

  void _openDocument(BuildContext context, String title, bool safety) {
    final link = documentUrl(
            Uri.base, Localizations.localeOf(context).languageCode,
            safety: safety)
        .toString();
    if (openExternalUrl(link)) return;
    showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
              scrollable: true,
              title: Text(title),
              content: SelectableText(link),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(AppLocalizations.of(ctx)!.commonOk))
              ],
            ));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final items = [
      (t.faqPost, t.faqPostAnswer),
      (t.faqApply, t.faqApplyAnswer),
      (t.faqFull, t.faqFullAnswer),
      (t.faqDone, t.faqDoneAnswer),
      (t.faqAddress, t.faqAddressAnswer),
      (t.faqDemo, t.faqDemoAnswer),
    ];
    const body = TextStyle(fontSize: 16, height: 1.5);
    final narrow = MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(16) > 20;
    return Scaffold(
      backgroundColor: feedSurface(context),
      appBar: sectionBar(context, privacy ? t.privacyPolicy : t.helpFaq),
      body: SafeArea(
          child: ListView(
        padding: sectionInsets(context),
        children: [
          if (privacy)
            SelectableText(t.privacyBody, style: body)
          else
            for (final (index, (question, answer)) in items.indexed)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                elevation: 0,
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  key: PageStorageKey(question),
                  shape: const Border(),
                  leading: narrow
                      ? null
                      : ExcludeSemantics(
                          child: CircleAvatar(
                          radius: 16,
                          backgroundColor: const Color(0xffe1f4eb),
                          foregroundColor: const Color(0xff074b3d),
                          child: Text('${index + 1}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                        )),
                  title: Text(question,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  expandedAlignment: Alignment.centerLeft,
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                  children: [Text(answer, style: body)],
                ),
              ),
          const Divider(height: 32),
          if (!privacy) ...[
            ListTile(
                title: Text(t.feedbackTitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => const FeedbackScreen()))),
            ListTile(
                title: Text(t.privacyPolicy),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showHelpPage(context, privacy: true)),
          ] else if (kIsWeb)
            ListTile(
                title: Text(t.privacyFull),
                trailing: const Text('↗', style: TextStyle(fontSize: 22)),
                onTap: () => _openDocument(context, t.privacyFull, false)),
          if (kIsWeb)
            ListTile(
                title: Text(t.childStandards),
                trailing: const Text('↗', style: TextStyle(fontSize: 22)),
                onTap: () => _openDocument(context, t.childStandards, true)),
        ],
      )),
    );
  }
}
