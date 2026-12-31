import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/demo/demo_store.dart';
import '../../core/models/application_model.dart';
import '../../core/providers.dart';
import '../../core/status.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'elver_feed.dart';

({int completed, int active}) sharedHistory(
    Iterable<ApplicationModel> applications, String me, String neighbour) {
  final active = <String>{};
  final completed = <String>{};
  if (me.isNotEmpty && neighbour.isNotEmpty && me != neighbour) {
    for (final a in applications) {
      if (a.archiveHiddenFor.contains(me) || a.id.isEmpty) continue;
      if (!(a.ownerId == me && a.applicantId == neighbour ||
          a.ownerId == neighbour && a.applicantId == me)) {
        continue;
      }
      if (a.status == ApplicationStatus.completed) completed.add(a.id);
      if (a.status == ApplicationStatus.active) active.add(a.id);
    }
  }
  return (completed: completed.length, active: active.length);
}

String? historyMessage(AppLocalizations t, ({int completed, int active}) h,
    {required bool partial}) {
  if (h.completed == 0 && h.active == 0) {
    return partial ? null : t.sharedFirst;
  }
  return [
    if (h.completed > 0) t.sharedDone(h.completed),
    if (h.active > 0) t.sharedActive(h.active),
  ].join(' ');
}

class NeighbourHistory extends ConsumerStatefulWidget {
  final String neighbour;
  const NeighbourHistory(this.neighbour, {super.key});
  @override
  ConsumerState<NeighbourHistory> createState() => _NeighbourHistoryState();
}

class _NeighbourHistoryState extends ConsumerState<NeighbourHistory> {
  String get viewer =>
      DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();
  late final me = viewer;
  late final applications =
      ref.read(applicationRepositoryProvider).watchApplications(me);

  @override
  Widget build(BuildContext context) {
    if (me.isEmpty ||
        me != viewer ||
        me == widget.neighbour ||
        widget.neighbour.isEmpty ||
        DemoStore.instance.isBlocked(widget.neighbour)) {
      return const SizedBox.shrink();
    }
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    return StreamBuilder<List<ApplicationModel>>(
        stream: applications,
        builder: (context, snap) {
          final rows = snap.data ?? const <ApplicationModel>[];
          final h = sharedHistory(rows, me, widget.neighbour);
          final partial =
              ref.read(applicationRepositoryProvider).hasMoreApplications;
          final title = partial ? t.sharedRecent : t.sharedHelp;
          final hidden = rows.any((a) =>
              a.archiveHiddenFor.contains(me) &&
              (a.ownerId == widget.neighbour ||
                  a.applicantId == widget.neighbour));
          final message = snap.hasData && !snap.hasError
              ? historyMessage(t, h, partial: partial || hidden)
              : null;
          final known = h.active + h.completed > 0 && !snap.hasError;
          return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Material(
                  color: AppColors.softOf(context),
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                      onTap: () => _guide(context, title, message),
                      child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            CircleAvatar(
                                radius: 19,
                                backgroundColor: const Color(0xffccebdc),
                                child: Icon(
                                    known
                                        ? Icons.handshake_outlined
                                        : Icons.shield_outlined,
                                    size: 21,
                                    color: feedInk)),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(
                                      message != null ? title : t.beforeMeeting,
                                      style: TextStyle(
                                          color: ink,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15)),
                                  if (message != null)
                                    Text(message,
                                        style: TextStyle(
                                            color: ink, height: 1.35)),
                                  const SizedBox(height: 3),
                                  Text(t.trustGuide,
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: AppColors.primaryOf(context),
                                          fontWeight: FontWeight.w600)),
                                ])),
                            Icon(Icons.chevron_right_rounded, color: ink),
                          ])))));
        });
  }

  void _guide(BuildContext context, String title, String? message) {
    final t = AppLocalizations.of(context)!;
    showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: feedSurface(context),
        constraints: const BoxConstraints(maxWidth: 510),
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        builder: (ctx) {
          final ink = feedForeground(ctx);
          Widget note(IconData icon, String title, String body) => Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: AppColors.primaryOf(ctx), size: 23),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: ink)),
                      const SizedBox(height: 4),
                      Text(body, style: TextStyle(height: 1.45, color: ink)),
                    ])),
              ]));
          return SafeArea(
              top: false,
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(t.beforeMeeting,
                            style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: ink)),
                        const SizedBox(height: 22),
                        note(Icons.alternate_email_rounded, t.verifiedBadge,
                            t.emailScope),
                        if (message != null)
                          note(Icons.handshake_outlined, title, message),
                        note(Icons.shield_outlined, t.safetyTipsTitle,
                            t.safetyTipsBody),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: Text(t.commonClose)),
                      ])));
        });
  }
}
