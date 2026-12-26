import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/invite.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/app_logo.dart';
import '../widgets/platform_card.dart';

/// Invite friends: a QR code of the landing link (scan to open
/// Elver), the link itself, and a copyable invite message. The
/// `ref=invite` tag is stored as the new user's referral source.
class InviteScreen extends StatelessWidget {
  const InviteScreen({super.key});

  Future<void> _copy(BuildContext context, String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(done)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final url = inviteUrl();
    return Scaffold(
      appBar: AppBar(title: Text(l10n.inviteFriends)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: AppLogo(size: 64)),
                  const SizedBox(height: 16),
                  Text(
                    l10n.inviteSubtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textOf(context),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border:
                            Border.all(color: AppColors.borderOf(context)),
                      ),
                      child: QrImageView(
                        data: url,
                        size: 220,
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
                  const SizedBox(height: 12),
                  Text(
                    l10n.inviteQrHint,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12.5, color: AppColors.mutedOf(context)),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    url,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryOf(context),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => _copy(
                      context,
                      inviteShareText(l10n.inviteMessage),
                      l10n.inviteLinkCopied,
                    ),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: Text(l10n.inviteFriends),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () =>
                        _copy(context, url, l10n.inviteLinkCopied),
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: Text(l10n.inviteCopyLink),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                  ),
                  const SizedBox(height: 18),
                  // Platform options for whoever receives the
                  // invite: Play (coming soon) + iOS/Web.
                  const PlatformCard(showInviteButton: false),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
