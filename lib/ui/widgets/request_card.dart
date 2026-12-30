import 'package:flutter/material.dart';
import 'listing_photo.dart';
import 'elver_feed.dart';
import 'category_art.dart';
import '../../core/demo/demo_store.dart';
import '../../core/demo_listing_copy.dart';
import '../../core/application_flow.dart';
import '../../core/models/request_model.dart';
import '../../core/status.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'category_style.dart';
import 'live_name.dart';
import 'translatable_text.dart';

class RequestCard extends StatelessWidget {
  final RequestModel request;
  final bool editorial;
  final VoidCallback onInterest;
  final VoidCallback? onTap;
  final bool showInterestButton;
  final String? matchLabel;
  final String? distanceLabel;
  final bool isFavorite;
  final VoidCallback? onFavoriteToggle;

  /// Marks the viewer's own listing in the feed.
  final bool isOwn;

  /// Viewer's own application status for this listing, if any.
  /// Live statuses (pending/chatting/active/waitlisted/completed)
  /// replace the interest CTA with a status label so the card
  /// never invites a duplicate interest; ended statuses
  /// (withdrawn/rejected/...) keep the CTA for re-interest.
  final String? myStatus;

  /// Tap action for the status label (open chat / detail).
  /// Null renders the status label disabled.
  final VoidCallback? onStatusTap;

  const RequestCard({
    super.key,
    required this.request,
    this.editorial = false,
    required this.onInterest,
    this.onTap,
    this.showInterestButton = true,
    this.matchLabel,
    this.distanceLabel,
    this.isFavorite = false,
    this.onFavoriteToggle,
    this.isOwn = false,
    this.myStatus,
    this.onStatusTap,
  });

  Widget _chip(
      BuildContext context, IconData? icon, String label, Color color) {
    // Chip text must stay AA in both themes: category colours are
    // tuned for light surfaces, so lighten them on dark ones.
    final fg = AppColors.isDark(context)
        ? Color.lerp(color, Colors.white, 0.45)!
        : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(AppColors.isDark(context) ? 0.22 : 0.11),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
        ),
      ]),
    );
  }

  bool get _liveStatus => myStatus != null && !canReapply(myStatus!);

  IconData get _statusIcon => switch (myStatus) {
        ApplicationStatus.pending => Icons.hourglass_top_rounded,
        ApplicationStatus.waitlisted => Icons.hourglass_bottom_rounded,
        ApplicationStatus.completed => Icons.check_circle_rounded,
        _ => Icons.chat_bubble_rounded,
      };

  String _statusLabel(AppLocalizations l10n) => switch (myStatus) {
        ApplicationStatus.pending => l10n.waitingForAcceptance,
        ApplicationStatus.waitlisted => l10n.waitlisted,
        ApplicationStatus.chatting => l10n.chat,
        ApplicationStatus.active => l10n.chat,
        ApplicationStatus.completed => l10n.completed,
        _ => l10n.waitingForAcceptance,
      };

  Widget _editorialHeader(BuildContext context, AppLocalizations t) {
    final ink = feedForeground(context);
    final muted = AppColors.mutedOf(context);
    final demo = request.sampleCopy(context);
    final sample = isGrocerySample(request);
    final offer = request.isOffer;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
          color: offer ? const Color(0xffcef1df) : const Color(0xfffff8ee),
          borderRadius: BorderRadius.circular(10)),
      child: Text(offer ? t.badgeOffer : t.feedRequest,
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color:
                  offer ? const Color(0xff075039) : const Color(0xffac3904))),
    );
    final favorite = onFavoriteToggle == null
        ? const SizedBox.shrink()
        : IconButton.filled(
            style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: isFavorite ? const Color(0xffcf3c29) : feedInk,
                minimumSize: const Size.square(38)),
            tooltip: isFavorite ? t.favoriteRemove : t.favoriteAdd,
            onPressed: onFavoriteToggle,
            icon: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 23));
    Widget copy(String value, TextStyle style) {
      if (demo == null && DemoStore.instance.translateMessages) {
        return TranslatableText(
            original: value,
            style: style,
            mutedColor: muted,
            maxLines: 2,
            showLoading: false);
      }
      return Text(value,
          style: style, maxLines: 2, overflow: TextOverflow.ellipsis);
    }

    final headline = copy(
        demo?.title ?? request.title,
        TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w800,
            height: 1.13,
            letterSpacing: -.55,
            color: ink));
    final description = copy(
        demo?.body ?? request.description,
        TextStyle(
            fontSize: 14.5, height: 1.34, color: AppColors.textOf(context)));
    return LayoutBuilder(builder: (context, b) {
      final wide = b.maxWidth > 680;
      final photo = sample || request.hasPhoto;
      final width = wide ? b.maxWidth * .4 : b.maxWidth;
      final h = wide ? 158.0 : width * .39;
      final art = Hero(
          tag: 'req-icon-${request.id}',
          child: CategoryArt(request.offerCategory,
              size: wide ? 122 : (b.maxWidth * .32).clamp(72.0, 114.0)));
      final cover = ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
              width: width,
              height: h,
              child: Stack(fit: StackFit.expand, children: [
                Hero(
                    tag: 'req-icon-${request.id}',
                    child: sample && !request.hasPhoto
                        ? Image.asset('assets/illustrations/groceries.jpg',
                            fit: BoxFit.cover)
                        : ListingPhoto(
                            request: request,
                            width: width,
                            height: h,
                            borderRadius: 14,
                            fallback: ColoredBox(
                                color: const Color(0xfffff5e2),
                                child: Center(
                                    child: CategoryArt(request.offerCategory,
                                        size: h * .86))))),
                Positioned(top: 8, left: 9, child: badge),
                Positioned(top: 3, right: 3, child: favorite),
              ])));
      final labelRow = Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [badge, favorite]);
      final words =
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (wide && !photo) labelRow,
        headline,
        const SizedBox(height: 6),
        description,
      ]);
      if (wide) {
        return Row(children: [
          photo ? cover : art,
          const SizedBox(width: 20),
          Expanded(child: words)
        ]);
      }
      if (photo) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [cover, const SizedBox(height: 10), words]);
      }
      return Column(children: [
        labelRow,
        Row(children: [art, const SizedBox(width: 12), Expanded(child: words)])
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = categoryStyle(request.offerCategory);
    final daysLeft = request.expiresAt.difference(DateTime.now()).inDays;
    final l10n = AppLocalizations.of(context)!;
    final daysLabel = daysLeft < 0 ? l10n.expired : l10n.daysLeft(daysLeft + 1);
    final demo = editorial ? null : request.sampleCopy(context);
    final surface = AppColors.surfaceOf(context);
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final titleStyle = TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        height: 1.2,
        letterSpacing: -.25,
        color: text);
    final descStyle = TextStyle(fontSize: 14, color: muted, height: 1.4);
    final cover = MediaQuery.sizeOf(context).width >= 740 ? 94.0 : 64.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: editorial
                ? const EdgeInsets.all(10)
                : const EdgeInsets.fromLTRB(16, 14, 12, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.xl),
              border: Border.all(color: AppColors.borderOf(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (editorial)
                  _editorialHeader(context, l10n)
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Hero(
                        tag: 'req-icon-${request.id}',
                        child: ListingPhoto(
                          request: request,
                          width: cover,
                          height: cover,
                          borderRadius: cover * .22,
                          fallback:
                              CategoryArt(request.offerCategory, size: cover),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (demo == null &&
                                DemoStore.instance.translateMessages)
                              TranslatableText(
                                original: request.title,
                                style: titleStyle,
                                mutedColor: muted,
                                maxLines: 2,
                                showLoading: false,
                              )
                            else
                              Text(demo?.title ?? request.title,
                                  style: titleStyle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 3),
                            if (demo == null &&
                                DemoStore.instance.translateMessages)
                              TranslatableText(
                                original: request.description,
                                style: descStyle,
                                mutedColor: muted,
                                maxLines: 2,
                                showLoading: false,
                              )
                            else
                              Text(demo?.body ?? request.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: descStyle),
                          ],
                        ),
                      ),
                      if (onFavoriteToggle != null)
                        IconButton(
                          tooltip: isFavorite
                              ? l10n.favoriteRemove
                              : l10n.favoriteAdd,
                          icon: Icon(
                            isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isFavorite ? const Color(0xFFE53935) : muted,
                            size: 23,
                          ),
                          onPressed: onFavoriteToggle,
                        ),
                    ],
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      if (editorial)
                        CircleAvatar(
                            radius: 13,
                            backgroundColor: const Color(0xffffdfaf),
                            child: Text(
                                request.ownerName.isEmpty
                                    ? '?'
                                    : request.ownerName.characters.first
                                        .toUpperCase(),
                                style: const TextStyle(
                                    color: feedInk,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13)))
                      else
                        Icon(Icons.person_outline_rounded,
                            size: 14, color: muted),
                      const SizedBox(width: 4),
                      Flexible(
                          child: LiveNameText(
                              uid: request.ownerId,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              fallback: request.ownerName,
                              style: TextStyle(fontSize: 12, color: muted))),
                      if (request.ownerVerified &&
                          !DemoStore.instance.demoMode) ...[
                        const SizedBox(width: 3),
                        Tooltip(
                          message: l10n.verifiedBadge,
                          child: Icon(Icons.verified_rounded,
                              size: 14, color: AppColors.primaryOf(context)),
                        ),
                      ],
                    ]),
                    if (distanceLabel != null)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.near_me_outlined, size: 14, color: muted),
                        const SizedBox(width: 3),
                        Text(distanceLabel!,
                            style: TextStyle(fontSize: 12, color: muted)),
                      ]),
                    if (request.locationLabel.isNotEmpty)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.location_on_outlined,
                            size: 14, color: muted),
                        const SizedBox(width: 3),
                        Text(
                          request.countryCode.isEmpty
                              ? request.locationLabel
                              : '${request.locationLabel}, ${request.countryCode}',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ]),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.schedule_rounded, size: 14, color: muted),
                      const SizedBox(width: 3),
                      Text(daysLabel,
                          style: TextStyle(fontSize: 12, color: muted)),
                    ]),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(builder: (context, constraints) {
                  final chips = Wrap(spacing: 6, runSpacing: 6, children: [
                    if (!editorial)
                      _chip(
                        context,
                        request.isOffer
                            ? Icons.volunteer_activism_rounded
                            : Icons.front_hand_rounded,
                        request.isOffer ? l10n.badgeOffer : l10n.badgeRequest,
                        request.isOffer
                            ? const Color(0xFFBF360C)
                            : AppColors.primary,
                      ),
                    if (!editorial)
                      _chip(
                        context,
                        null,
                        request.subcategory.isEmpty
                            ? localizedCategory(context, request.offerCategory)
                            : localizedSkill(context, request.subcategory),
                        style.color,
                      ),
                    if (request.isGroup)
                      _chip(
                        context,
                        Icons.groups_rounded,
                        request.isFull
                            ? l10n.fullBadge
                            : request.capacityCountLabel,
                        AppColors.primary,
                      )
                    else if (request.capacity > 1)
                      _chip(
                        context,
                        Icons.people_outline_rounded,
                        request.isFull
                            ? l10n.fullBadge
                            : request.capacityCountLabel,
                        AppColors.primary,
                      ),
                    if (request.isUnlimited && !request.isGroup)
                      _chip(
                        context,
                        Icons.all_inclusive_rounded,
                        l10n.unlimitedBadge,
                        AppColors.primary,
                      ),
                    if (request.communityName.isNotEmpty)
                      _chip(context, Icons.groups_outlined,
                          request.communityName, AppColors.primary),
                    if (request.isCommunityOnly)
                      _chip(context, Icons.lock_rounded,
                          l10n.communityOnlyBadge, AppColors.primary),
                    if (isOwn)
                      _chip(context, Icons.person_rounded, l10n.yourListing,
                          AppColors.primary),
                    if (!showInterestButton && _liveStatus)
                      _chip(context, _statusIcon, _statusLabel(l10n),
                          AppColors.primary),
                    if (matchLabel != null &&
                        (!editorial || !DemoStore.instance.demoMode))
                      _chip(context, Icons.auto_awesome_rounded, matchLabel!,
                          AppColors.primary),
                  ]);
                  if (editorial && constraints.maxWidth < 680) {
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (chips.children.isNotEmpty)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: chips),
                          if (showInterestButton)
                            FilledButton(
                                onPressed:
                                    _liveStatus ? onStatusTap : onInterest,
                                style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xff004735),
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(0, 44),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(13))),
                                child: Text(
                                    _liveStatus
                                        ? _statusLabel(l10n)
                                        : request.isFull
                                            ? l10n.joinWaitlist
                                            : request.isOffer
                                                ? l10n.iAmInterested
                                                : l10n.iCanHelp,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16))),
                        ]);
                  }
                  if (!showInterestButton) return chips;
                  final button = FilledButton.tonalIcon(
                    onPressed: _liveStatus ? onStatusTap : onInterest,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.pill)),
                    ),
                    icon: Icon(
                      _liveStatus
                          ? _statusIcon
                          : request.isOffer
                              ? Icons.chat_bubble_outline_rounded
                              : Icons.favorite_rounded,
                      size: 17,
                    ),
                    label: Text(_liveStatus
                        ? _statusLabel(l10n)
                        : request.isFull
                            ? l10n.joinWaitlist
                            : request.isOffer
                                ? l10n.iAmInterested
                                : l10n.iCanHelp),
                  );
                  // Narrow card / large text: stack instead of squeezing
                  // the chips into a sliver next to the CTA.
                  if (constraints.maxWidth < 340) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        chips,
                        const SizedBox(height: 10),
                        SizedBox(width: double.infinity, child: button),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: chips),
                      const SizedBox(width: 8),
                      button,
                    ],
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
