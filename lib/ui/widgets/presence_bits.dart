import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/chat_presence.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';

/// Throttled typing signal for a chat composer: sends `true` at
/// most every 3 seconds while text is present, `false` after a
/// short idle pause, on send, or on dispose. The stored signal
/// also expires on its own (kTypingWindow) if the app dies.
class TypingSignal {
  final void Function(bool typing) _send;
  Timer? _idleTimer;
  DateTime? _lastSentAt;
  bool _active = false;

  TypingSignal(this._send);

  void onTextChanged(String text) {
    if (text.trim().isEmpty) {
      stop();
      return;
    }
    final now = DateTime.now();
    if (!_active ||
        _lastSentAt == null ||
        now.difference(_lastSentAt!) > const Duration(seconds: 3)) {
      _active = true;
      _lastSentAt = now;
      _send(true);
    }
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 4), stop);
  }

  void stop() {
    _idleTimer?.cancel();
    if (_active) {
      _active = false;
      _send(false);
    }
  }

  void dispose() {
    stop();
    _idleTimer?.cancel();
  }
}

/// "Ayşe is typing…" line above the composer (hidden when nobody
/// else is typing). Rebuilds on a 2s tick so an expired signal
/// disappears even without a new presence snapshot.
class TypingIndicator extends StatefulWidget {
  final List<ChatPresence> presence;
  final String selfUid;
  const TypingIndicator({
    super.key,
    required this.presence,
    required this.selfUid,
  });

  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<TypingIndicator> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typing =
        typingOthers(widget.presence, widget.selfUid, DateTime.now());
    if (typing.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final names =
        typing.map((p) => p.name.trim()).where((n) => n.isNotEmpty).toList();
    final label = names.isEmpty
        ? l10n.typingGeneric
        : l10n.typingIndicator(names.join(', '));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.more_horiz_rounded,
                size: 16, color: AppColors.mutedOf(context)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: AppColors.mutedOf(context),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Read receipt under my latest message: Seen / Seen by n / Sent.
class SeenLine extends StatelessWidget {
  final int seenBy;
  final bool group;
  const SeenLine({super.key, required this.seenBy, this.group = false});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final seen = seenBy > 0;
    final label = !seen
        ? l10n.sentLabel
        : group
            ? l10n.seenByCount(seenBy)
            : l10n.seenLabel;
    return Padding(
      padding: const EdgeInsets.only(right: 4, bottom: 6),
      child: Align(
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              seen ? Icons.done_all_rounded : Icons.done_rounded,
              size: 14,
              color: seen
                  ? AppColors.primaryOf(context)
                  : AppColors.mutedOf(context),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: AppColors.mutedOf(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
