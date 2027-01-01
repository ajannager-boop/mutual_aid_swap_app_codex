import 'package:flutter/material.dart';
import '../../core/chat_format.dart';
import '../../core/listing_discovery.dart';
import '../../core/models/message_model.dart';
import '../../l10n/app_localizations.dart';
import 'elver_feed.dart';

class ThreadHistory extends StatefulWidget {
  /// Non-message context scrolls away with the oldest loaded messages.
  final Widget? introduction;
  final List<MessageModel> messages;
  final String uid;
  final ScrollController controller;
  final Widget Function(BuildContext, MessageModel, ChatSeparator?, bool)
      bubble;
  final ValueChanged<List<MessageModel>> onSeen;
  const ThreadHistory(
      {super.key,
      required this.uid,
      required this.messages,
      this.introduction,
      required this.controller,
      required this.bubble,
      required this.onSeen});
  @override
  State<ThreadHistory> createState() => _ThreadHistoryState();
}

class _ThreadHistoryState extends State<ThreadHistory> {
  bool searching = false, media = false, away = false;
  String query = '';
  @override
  void didUpdateWidget(ThreadHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.messages.isNotEmpty &&
        widget.messages.last.senderId == widget.uid &&
        (oldWidget.messages.isEmpty ||
            oldWidget.messages.last.id != widget.messages.last.id)) {
      searching = false;
      media = false;
      query = '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reset();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scroll);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scroll);
    super.dispose();
  }

  void _scroll() {
    if (!widget.controller.hasClients) return;
    final next = widget.controller.offset > 220;
    if (next != away) setState(() => away = next);
  }

  void _reset() {
    if (widget.controller.hasClients) widget.controller.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final filtered = media || query.isNotEmpty;
    final list = filtered
        ? widget.messages
            .where((m) =>
                (!media || m.isFile || m.isPhoto) &&
                (query.isEmpty ||
                    foldForSearch('${m.senderName} ${m.text} ${m.fileName}')
                        .contains(query)))
            .toList()
        : widget.messages;
    if (!filtered && !away && ModalRoute.isCurrentOf(context) != false) {
      widget.onSeen(widget.messages);
    }
    final labels = chatSeparators(
        list.map((m) => m.createdAt.toLocal()).toList(), DateTime.now());
    return Column(children: [
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          child: Row(children: [
            Expanded(
                flex: searching ? 1 : 3,
                child: searching
                    ? TextField(
                        autofocus: true,
                        onChanged: (value) {
                          _reset();
                          setState(() => query = foldForSearch(value.trim()));
                        },
                        decoration: InputDecoration(
                            isDense: true,
                            hintText: t.threadSearchHint,
                            suffixIcon: IconButton(
                                tooltip: MaterialLocalizations.of(context)
                                    .closeButtonTooltip,
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  _reset();
                                  setState(() {
                                    searching = false;
                                    query = '';
                                  });
                                })))
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                            onPressed: () => setState(() => searching = true),
                            icon: const Icon(Icons.search_rounded, size: 19),
                            label: Text(t.threadFind,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis)))),
            if (filtered)
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text('${list.length}',
                      style: const TextStyle(fontWeight: FontWeight.w800))),
            if (searching)
              IconButton(
                  tooltip: t.threadMedia,
                  isSelected: media,
                  selectedIcon: const Icon(Icons.folder_rounded),
                  icon: const Icon(Icons.folder_outlined),
                  onPressed: _toggleMedia)
            else
              Flexible(
                  flex: 2,
                  child: ChoiceChip(
                      label:
                          Text(t.threadMedia, overflow: TextOverflow.ellipsis),
                      avatar: const Icon(Icons.folder_outlined, size: 17),
                      selected: media,
                      showCheckmark: false,
                      onSelected: (_) => _toggleMedia()))
          ])),
      Expanded(
          child: list.isEmpty
              ? Center(child: Text(t.profileNoMatch))
              : Stack(children: [
                  ListView.builder(
                      reverse: true,
                      controller: widget.controller,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      itemCount: list.length +
                          (!filtered && widget.introduction != null ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == list.length) return widget.introduction!;
                        final i = list.length - 1 - index;
                        final m = list[i];
                        return KeyedSubtree(
                            key: ValueKey(m.id),
                            child: widget.bubble(context, m, labels[i],
                                m.id == widget.messages.last.id));
                      }),
                  if (away)
                    Positioned(
                        right: 14,
                        bottom: 10,
                        child: IconButton.filled(
                            style: IconButton.styleFrom(
                                backgroundColor: feedInk,
                                foregroundColor: Colors.white),
                            tooltip: t.threadLatest,
                            icon: const Icon(Icons.arrow_downward_rounded),
                            onPressed: () => widget.controller.animateTo(0,
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOut)))
                ]))
    ]);
  }

  void _toggleMedia() {
    _reset();
    setState(() => media = !media);
  }
}
