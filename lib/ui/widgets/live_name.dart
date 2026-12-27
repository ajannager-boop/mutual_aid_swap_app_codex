import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

/// Resolves a person's CURRENT profile name by uid, falling back
/// to the denormalized copy stored on the listing/message/
/// notification when the profile cannot be read (deleted account,
/// offline, legacy seed data).
///
/// Denormalized names (ownerName, senderName, actorName, ...)
/// are snapshots from creation time; showing them verbatim made
/// a profile rename invisible on everything created before it.
/// Surfaces that name a person go through here instead.
class LiveName extends ConsumerWidget {
  final String uid;
  final String fallback;
  final Widget Function(String name) builder;

  const LiveName({
    super.key,
    required this.uid,
    required this.fallback,
    required this.builder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (uid.isEmpty) return builder(fallback);
    final live = ref.watch(displayNameProvider(uid)).valueOrNull ?? '';
    return builder(live.isNotEmpty ? live : fallback);
  }
}

/// [LiveName] as a plain [Text].
class LiveNameText extends StatelessWidget {
  final String uid;
  final String fallback;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  const LiveNameText({
    super.key,
    required this.uid,
    required this.fallback,
    this.style,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    return LiveName(
      uid: uid,
      fallback: fallback,
      builder: (name) =>
          Text(name, style: style, maxLines: maxLines, overflow: overflow),
    );
  }
}
