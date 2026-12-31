import '../../core/locale_provider.dart';
import '../widgets/category_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/invite.dart';
import '../../core/models/community_model.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/elver_feed.dart';
import '../widgets/section_page.dart';
import '../widgets/platform_card.dart';

class InviteScreen extends StatefulWidget {
  final InviteVisit initial;
  const InviteScreen({super.key, this.initial = InviteVisit.general});
  @override
  State<InviteScreen> createState() => _InviteState();
}

class _InviteState extends State<InviteScreen> {
  late InviteVisit visit = widget.initial;
  String? language;
  Future<void> _copy(String text, String done) async {
    final t = AppLocalizations.of(context)!;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      done = t.actionFailedRetry;
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final lang = language ?? Localizations.localeOf(context).languageCode;
    final copy = lookupAppLocalizations(Locale(lang));
    final url = visitUrl(visit,
        language: language ?? (visit == InviteVisit.general ? null : lang));
    final message = switch (visit) {
      InviteVisit.general => copy.inviteMessage,
      InviteVisit.eindhoven => copy.inviteArrivalText,
      InviteVisit.week => copy.inviteWeekText
    };
    return Scaffold(
        backgroundColor: feedSurface(context),
        appBar: sectionBar(context, t.inviteFriends),
        body: SafeArea(
            child: SingleChildScrollView(
                padding: sectionInsets(context),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: ElverWordmark(size: 38)),
                      const SizedBox(height: 12),
                      Text(t.inviteSubtitle,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: feedForeground(context))),
                      const SizedBox(height: 18),
                      DropdownButtonFormField<InviteVisit>(
                          initialValue: visit,
                          isExpanded: true,
                          decoration: InputDecoration(
                              labelText: t.inviteAudience,
                              prefixIcon: const Icon(Icons.groups_outlined)),
                          items: [
                            for (final pair in [
                              (InviteVisit.general, t.inviteGeneral),
                              (InviteVisit.eindhoven, t.inviteArrival),
                              (InviteVisit.week, t.inviteWeek)
                            ])
                              DropdownMenuItem(
                                  value: pair.$1,
                                  child: Text(pair.$2,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis))
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => visit = v);
                          }),
                      const SizedBox(height: 12),
                      Text(t.inviteLanguage,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Wrap(spacing: 6, children: [
                        for (final code in supportedLanguageCodes)
                          ChoiceChip(
                              label: Text(languageNativeNames[code]!),
                              showCheckmark: false,
                              selected: lang == code,
                              selectedColor: feedInk,
                              labelStyle: TextStyle(
                                  color: lang == code
                                      ? Colors.white
                                      : feedForeground(context)),
                              onSelected: (_) =>
                                  setState(() => language = code))
                      ]),
                      const SizedBox(height: 10),
                      Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                              color: const Color(0xffffefda),
                              borderRadius: BorderRadius.circular(20)),
                          child: Row(children: [
                            Expanded(
                                child: SelectableText(message,
                                    style: const TextStyle(
                                        color: feedInk,
                                        height: 1.4,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15))),
                            if (MediaQuery.sizeOf(context).width >= 460) ...[
                              const SizedBox(width: 12),
                              CategoryArt(
                                  visit == InviteVisit.eindhoven
                                      ? 'vehicle'
                                      : 'social',
                                  size: 80)
                            ]
                          ])),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                          onPressed: () =>
                              _copy('$message\n$url', t.messageCopied),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: Text(t.copyInviteText),
                          style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xff105b49),
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(48))),
                      OutlinedButton.icon(
                          onPressed: () => _copy(url, t.inviteLinkCopied),
                          icon: const Icon(Icons.link_rounded),
                          label: Text(t.inviteCopyLink)),
                      const SizedBox(height: 12),
                      Center(
                          child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                      color: AppColors.borderOf(context))),
                              child: QrImageView(
                                  data: url,
                                  size: 196,
                                  backgroundColor: Colors.white,
                                  semanticsLabel: url,
                                  eyeStyle: const QrEyeStyle(
                                      eyeShape: QrEyeShape.square,
                                      color: feedInk),
                                  dataModuleStyle: const QrDataModuleStyle(
                                      dataModuleShape: QrDataModuleShape.square,
                                      color: feedInk)))),
                      const SizedBox(height: 10),
                      Text(t.inviteQrHint, textAlign: TextAlign.center),
                      SelectableText(url,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 12,
                              color: AppColors.primaryOf(context))),
                      const SizedBox(height: 16),
                      const PlatformCard(showInviteButton: false)
                    ]))));
  }
}

/// Printable QR poster for a community pilot: big code, community
/// name, invite code for people who prefer typing. Screenshot or
/// print this page for the hallway / community centre board.
class CommunityPosterScreen extends StatelessWidget {
  final CommunityModel community;
  final String inviteCode;
  const CommunityPosterScreen(
      {super.key, required this.community, required this.inviteCode});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final url = communityInviteUrl(community.id, inviteCode);
    return Scaffold(
      backgroundColor: feedSurface(context),
      appBar: sectionBar(context, l10n.posterTitle),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Container(
                padding: const EdgeInsets.fromLTRB(28, 32, 28, 32),
                decoration: BoxDecoration(
                  color: const Color(0xff105b49),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(
                        child: ElverWordmark(size: 36, color: Colors.white)),
                    const SizedBox(height: 18),
                    Text(
                      l10n.posterHeadline,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.posterSubtitle(community.name),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 15, height: 1.45, color: Colors.white70),
                    ),
                    const SizedBox(height: 24),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: QrImageView(
                          data: url,
                          size: 240,
                          backgroundColor: Colors.white,
                          eyeStyle: const QrEyeStyle(
                            eyeShape: QrEyeShape.square,
                            color: AppColors.primaryDark,
                          ),
                          dataModuleStyle: const QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.square,
                            color: AppColors.primaryDark,
                          ),
                          semanticsLabel: url,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${l10n.inviteCodeLabel}: $inviteCode',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      url,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 12.5, color: Colors.white70),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      l10n.posterScanHint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 12.5, height: 1.4, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
