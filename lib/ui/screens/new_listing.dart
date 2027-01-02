import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../core/demo/demo_store.dart';
import '../../core/listing_templates.dart';
import '../../core/models/request_model.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/elver_feed.dart';
import 'my_requests_screen.dart';
import 'request_form.dart';

Future<void> showNewListing(
  BuildContext context, {
  bool startWithOffer = false,
  bool event = false,
  bool guided = kIsWeb,
  String? initialSkill,
  ListingTemplate? idea,
  RequestModel? copyFrom,
  ValueChanged<String>? focusHere,
}) async {
  RequestModel? created;
  final demo = DemoStore.instance.demoMode;
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => RequestFormDialog(
      startWithOffer: startWithOffer,
      event: event,
      guided: guided,
      initialSkill: initialSkill,
      idea: idea,
      copyFrom: copyFrom,
      onPublished: (r) => created = r,
    ),
  );
  final listing = created;
  if (!context.mounted ||
      saved != true ||
      listing == null ||
      demo != DemoStore.instance.demoMode) {
    return;
  }
  final manage = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 500),
      backgroundColor: feedSurface(context),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) {
        final t = AppLocalizations.of(ctx)!;
        final ink = feedForeground(ctx);
        Widget step(IconData icon, String label) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 21, color: AppColors.primaryOf(ctx)),
              const SizedBox(width: 12),
              Expanded(
                  child:
                      Text(label, style: TextStyle(color: ink, height: 1.4))),
            ]));
        return SafeArea(
            top: false,
            child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(
                          child: CircleAvatar(
                              radius: 28,
                              backgroundColor: Color(0xffd7f3df),
                              child: Icon(Icons.task_alt_rounded,
                                  color: feedInk, size: 33))),
                      const SizedBox(height: 12),
                      Text(demo ? t.postDemoReady : t.postReady,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 23,
                              color: ink)),
                      const SizedBox(height: 6),
                      Text(listing.title,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: AppColors.mutedOf(ctx),
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 18),
                      Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                              color: AppColors.softOf(ctx),
                              borderRadius: BorderRadius.circular(18)),
                          child: Column(children: [
                            step(Icons.forum_outlined,
                                demo ? t.postDemoHint : t.postReplies),
                            if (!demo)
                              step(Icons.event_available_outlined, t.postPlan),
                          ])),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                          onPressed: () => Navigator.pop(ctx, true),
                          icon: const Icon(Icons.article_outlined),
                          label: Text(t.postManage)),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(t.commonClose)),
                    ])));
      });
  if (manage != true || !context.mounted) return;
  if (focusHere != null) {
    focusHere(listing.id);
  } else {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => MyRequestsScreen(focusListingId: listing.id)));
  }
}
