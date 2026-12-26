import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/calendar_ics.dart';
import '../../core/export_download.dart';
import '../../core/listing_discovery.dart';
import '../../core/models/request_model.dart';
import '../../l10n/app_localizations.dart';

/// Adds a group event to the user's calendar as an .ics file:
/// a browser download on web, clipboard elsewhere (no calendar
/// plugin in the dependency set). Location stays the approximate
/// public area — exact meeting details are shared in chat only.
Future<void> addEventToCalendar(
    BuildContext context, RequestModel request) async {
  final eventAt = request.eventAt;
  if (eventAt == null) return;
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  final ics = buildEventIcs(
    uid: 'elver-${request.id}',
    title: request.title,
    start: eventAt,
    description: request.description,
    location: request.countryCode.isEmpty
        ? request.locationLabel
        : '${request.locationLabel}, ${request.countryCode}',
    url: listingShareUrl(request.id),
  );
  final downloaded = downloadTextFile(
    icsFileName(request.title),
    ics,
    mime: 'text/calendar;charset=utf-8',
  );
  if (downloaded) {
    messenger
        .showSnackBar(SnackBar(content: Text(l10n.calendarDownloaded)));
    return;
  }
  await Clipboard.setData(ClipboardData(text: ics));
  messenger.showSnackBar(SnackBar(content: Text(l10n.calendarCopied)));
}

/// Outlined "Add to calendar" button, hidden when the listing has
/// no future event time.
class AddToCalendarButton extends StatelessWidget {
  final RequestModel request;
  const AddToCalendarButton({super.key, required this.request});

  @override
  Widget build(BuildContext context) {
    final eventAt = request.eventAt;
    if (eventAt == null || !eventAt.isAfter(DateTime.now())) {
      return const SizedBox.shrink();
    }
    return OutlinedButton.icon(
      onPressed: () => addEventToCalendar(context, request),
      icon: const Icon(Icons.event_available_rounded, size: 18),
      label: Text(AppLocalizations.of(context)!.addToCalendar),
    );
  }
}
