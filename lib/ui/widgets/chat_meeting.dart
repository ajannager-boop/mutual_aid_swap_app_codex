import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/chat_meeting.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'elver_feed.dart';

final meetingTitles = {
  for (final locale in AppLocalizations.supportedLocales)
    lookupAppLocalizations(locale).meetTitle
};
final meetingReplies = {
  for (final locale in AppLocalizations.supportedLocales)
    lookupAppLocalizations(locale).meetConfirm
};

class MeetingEditor extends StatefulWidget {
  final ChatMeeting? previous;
  final bool editing;
  const MeetingEditor({super.key, this.previous, this.editing = false});
  @override
  State<MeetingEditor> createState() => _MeetingEditorState();
}

class _MeetingEditorState extends State<MeetingEditor> {
  late final place = TextEditingController(text: widget.previous?.place);
  DateTime? day;
  TimeOfDay? time;
  bool invalid = false;
  @override
  void initState() {
    super.initState();
    final start = widget.previous?.start;
    if (widget.editing && start != null) {
      day = DateUtils.dateOnly(start);
      time = TimeOfDay.fromDateTime(start);
    }
  }

  @override
  void dispose() {
    place.dispose();
    super.dispose();
  }

  Future<void> _day() async {
    final now = DateTime.now();
    final first = DateUtils.dateOnly(now);
    final last = DateTime(now.year + 1, now.month, now.day);
    final picked = await showDatePicker(
        context: context,
        firstDate: first,
        lastDate: last,
        initialDate: day != null && !day!.isBefore(first) && !day!.isAfter(last)
            ? day
            : first);
    if (picked != null && mounted) {
      setState(() {
        day = picked;
        invalid = false;
      });
    }
  }

  Future<void> _time() async {
    final picked = await showTimePicker(
        context: context,
        initialTime: time ?? const TimeOfDay(hour: 18, minute: 0));
    if (picked != null && mounted) {
      setState(() {
        time = picked;
        invalid = false;
      });
    }
  }

  void _add() {
    final d = day!, h = time!;
    final when = DateTime(d.year, d.month, d.day, h.hour, h.minute);
    if (!when.isAfter(DateTime.now()) ||
        when.hour != h.hour ||
        when.minute != h.minute ||
        when.day != d.day) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(
        context,
        ChatMeeting(
            when, place.text.trim().replaceAll(RegExp(r'[\r\n]+'), ' ')));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    return SafeArea(
        top: false,
        child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                20, 18, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(widget.editing ? t.meetEdit : t.meetSuggest,
                            style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                                color: ink))),
                    IconButton(
                        onPressed: () => Navigator.pop(context),
                        tooltip: t.commonClose,
                        icon: const Icon(Icons.close_rounded))
                  ]),
                  Text(t.meetHint,
                      style: TextStyle(
                          height: 1.4, color: AppColors.mutedOf(context))),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                      onPressed: _day,
                      icon: const Icon(Icons.calendar_today_outlined, size: 19),
                      label: Text(day == null
                          ? t.meetDay
                          : DateFormat.yMMMEd(t.localeName).format(day!))),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                      onPressed: _time,
                      icon: const Icon(Icons.schedule_rounded, size: 20),
                      label: Text(
                          time == null ? t.meetTime : time!.format(context))),
                  if (invalid)
                    Text(t.meetFuture,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  const SizedBox(height: 16),
                  TextField(
                      controller: place,
                      maxLength: 100,
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                          labelText: t.meetPlace,
                          prefixIcon: const Icon(Icons.place_outlined),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16)))),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                      onPressed: day != null &&
                              time != null &&
                              place.text.trim().isNotEmpty
                          ? _add
                          : null,
                      icon: const Icon(Icons.add_comment_outlined),
                      label:
                          Text(widget.editing ? t.commonSave : t.meetInsert)),
                ])));
  }
}

class MeetingBubble extends StatelessWidget {
  final ChatMeeting meeting;
  final bool mine;
  final bool isReply;
  final Widget? before, after;
  final VoidCallback? agree, alternative;
  const MeetingBubble(
      {super.key,
      required this.meeting,
      required this.mine,
      this.isReply = false,
      this.before,
      this.after,
      this.agree,
      this.alternative});
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = mine ? Colors.white : feedForeground(context);
    final start = meeting.start;
    Widget line(IconData icon, String label) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: ink),
          const SizedBox(width: 8),
          Expanded(
              child: Text(label,
                  style: TextStyle(color: ink, fontSize: 14, height: 1.35))),
        ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (before != null) ...[before!, const Divider(height: 22)],
      Text(isReply ? t.meetConfirm : t.meetTitle,
          style:
              TextStyle(color: ink, fontWeight: FontWeight.w900, fontSize: 16)),
      line(Icons.calendar_month_outlined,
          DateFormat.yMMMEd(t.localeName).format(start)),
      line(Icons.schedule_rounded,
          '${TimeOfDay.fromDateTime(start).format(context)} · ${t.meetLocal}'),
      line(Icons.place_outlined, meeting.place),
      if (after != null) ...[const Divider(height: 22), after!],
      if (!isReply &&
          agree != null &&
          alternative != null &&
          start.isAfter(DateTime.now())) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 4, children: [
          FilledButton(onPressed: agree, child: Text(t.meetAgree)),
          OutlinedButton(onPressed: alternative, child: Text(t.meetOther)),
        ]),
      ]
    ]);
  }
}
