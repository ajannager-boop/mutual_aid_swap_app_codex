import 'package:flutter/material.dart';
import '../../core/event_calendar.dart';
import '../../core/event_time.dart';
import '../../core/export_download.dart';
import '../../core/models/request_model.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'category_art.dart';
import 'elver_feed.dart';

class EventDetails extends StatelessWidget {
  final RequestModel request;
  final String title;
  const EventDetails({super.key, required this.request, required this.title});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final start = eventStart(request.description);
    final now = DateTime.now();
    final started = start != null && !start.isAfter(now);
    final active = !started && request.isOpen && !request.isExpired;
    final date = start == null
        ? t.eventUndated
        : MaterialLocalizations.of(context).formatFullDate(start);
    final remaining = request.isUnlimited
        ? t.unlimitedBadge
        : request.isFull
            ? t.groupFull
            : '${t.eventFree} · ${request.capacity - request.acceptedCount}';
    return Container(
        padding: const EdgeInsets.all(16),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
            color: AppColors.surfaceOf(context),
            border: Border.all(color: AppColors.borderOf(context)),
            borderRadius: BorderRadius.circular(22)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CategoryArt(
                request.subcategory == 'cycling_tour'
                    ? 'vehicle'
                    : request.offerCategory,
                size: 64),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(date,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: feedForeground(context))),
                  if (start != null)
                    Text(
                        '${TimeOfDay.fromDateTime(start).format(context)} · ${t.eventLocal}',
                        style: TextStyle(
                            color: AppColors.mutedOf(context), fontSize: 13)),
                ])),
          ]),
          const SizedBox(height: 14),
          Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (request.locationLabel.isNotEmpty)
                  Text(request.locationLabel,
                      style: TextStyle(
                          color: feedForeground(context),
                          fontWeight: FontWeight.w700)),
                if (started || active)
                  Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                          color: const Color(0xffffebce),
                          borderRadius: BorderRadius.circular(14)),
                      child: Text(started ? t.eventStarted : remaining,
                          style: const TextStyle(
                              color: feedInk, fontWeight: FontWeight.w700))),
              ]),
          if (active && start != null) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xff105b49),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46)),
                onPressed: () {
                  final data =
                      eventCalendar(request, title: title, now: DateTime.now());
                  if (data == null ||
                      !downloadTextFile(
                          'Elver-${start.toIso8601String().substring(0, 10)}.ics',
                          data,
                          mime: 'text/calendar;charset=utf-8')) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(t.eventDownloadError)));
                  }
                },
                icon: const Icon(Icons.calendar_month_rounded),
                label: Text(t.eventDownload, textAlign: TextAlign.center)),
            const SizedBox(height: 8),
            Text(t.eventImportHint,
                style: TextStyle(
                    color: AppColors.mutedOf(context),
                    fontSize: 12.5,
                    height: 1.4)),
          ],
        ]));
  }
}
