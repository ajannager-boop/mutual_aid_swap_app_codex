import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/invite.dart';
import '../../core/open_external.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../screens/invite_screen.dart';
import 'install_sheet.dart';

/// "Invite / get Elver on every platform" card, used on the
/// login/welcome page and the Invite screen. Home and Settings
/// deliberately have no platform panel (Ercan 2026-12-26):
/// Settings keeps only the small QR row + install-shortcut row.
///
/// Google Play shows a disabled "coming soon" button until
/// [kPlayStoreUrl] is set. iOS/Web opens the /get landing page
/// in a new browser tab on web; on native (no url_launcher) it
/// copies the invite link instead.
class PlatformCard extends StatelessWidget {
  /// Hide the QR/share button on the Invite screen itself, where
  /// the QR is already on display.
  final bool showInviteButton;

  /// Render on the deep-pine hero background (login/welcome page):
  /// translucent panel, cream text, light outlined buttons.
  final bool onDark;

  const PlatformCard(
      {super.key, this.showInviteButton = true, this.onDark = false});

  Future<void> _openOrCopy(BuildContext context, String url) async {
    final l10n = AppLocalizations.of(context)!;
    if (openExternalUrl(url)) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.inviteLinkCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final playLive = kPlayStoreUrl.isNotEmpty;
    final titleColor =
        onDark ? AppColors.background : AppColors.textOf(context);
    final subtitleColor = onDark
        ? AppColors.background.withOpacity(0.75)
        : AppColors.mutedOf(context);
    final outlineStyle = onDark
        ? OutlinedButton.styleFrom(
            foregroundColor: AppColors.background,
            disabledForegroundColor: AppColors.background.withOpacity(0.55),
            side: BorderSide(color: AppColors.background.withOpacity(0.45)),
            minimumSize: const Size.fromHeight(48),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          )
        : OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: onDark
            ? Colors.white.withOpacity(0.08)
            : AppColors.softOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: onDark
                ? Colors.white.withOpacity(0.22)
                : AppColors.borderOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.amber,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.qr_code_2_rounded,
                    color: AppColors.primaryDark, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.inviteFriends,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.platformCardSubtitle,
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.3,
                          color: subtitleColor),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (showInviteButton) ...[
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const InviteScreen()),
              ),
              icon: const Icon(Icons.share_rounded, size: 18),
              label: Text(l10n.inviteQrShare),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  // Disabled (greyed, dashed feel via label) until
                  // the Play listing exists; then it opens/copies
                  // the store link like the iOS/Web button.
                  onPressed: playLive
                      ? () => _openOrCopy(context, kPlayStoreUrl)
                      : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 19),
                  label: Text(
                    playLive ? l10n.platformPlayGet : l10n.platformPlaySoon,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: outlineStyle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  // On web this device can install Elver right
                  // here: same native prompt / instructions as
                  // Settings. /get is only for QR / other
                  // devices (native app copies/opens the link).
                  onPressed: () => kIsWeb
                      ? showInstallSheet(context)
                      : _openOrCopy(context, inviteUrl()),
                  icon: const Icon(Icons.phone_iphone_rounded, size: 18),
                  label: Text(
                    l10n.platformIosWeb,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: outlineStyle,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
