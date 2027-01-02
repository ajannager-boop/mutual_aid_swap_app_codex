import '../widgets/listing_gallery_editor.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../widgets/elver_feed.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants.dart';
import '../../core/event_time.dart';
import '../../core/listing_draft.dart';
import '../../core/listing_templates.dart';
import '../../core/demo/demo_store.dart';
import '../../core/models/community_model.dart';
import '../../core/models/request_model.dart';
import '../../core/places.dart';
import '../../core/providers.dart';
import '../../core/repositories/photo_repository.dart';
import '../../core/rate_limiter.dart';
import '../../core/taxonomy.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_style.dart';
import '../widgets/category_art.dart';
import '../widgets/place_picker.dart';

class RequestFormDialog extends ConsumerStatefulWidget {
  final RequestModel? existing;
  final RequestModel? copyFrom;
  final bool startWithOffer;
  final bool event;
  final String? initialSkill;
  final ListingTemplate? idea;
  final ValueChanged<RequestModel>? onPublished;
  final bool guided;
  const RequestFormDialog(
      {super.key,
      this.existing,
      this.copyFrom,
      this.startWithOffer = false,
      this.event = false,
      this.initialSkill,
      this.idea,
      this.onPublished,
      this.guided = kIsWeb})
      : assert(existing == null || copyFrom == null);
  @override
  ConsumerState<RequestFormDialog> createState() => _RequestFormDialogState();
}

class _RequestFormDialogState extends ConsumerState<RequestFormDialog> {
  late final TextEditingController _title;
  late final TextEditingController _desc;
  late final TextEditingController _reward;
  late String _category;
  String _subcategory = '';
  late String _kind;
  Place? _place;
  bool _placeTouched = false;
  late int _validDays;
  bool _busy = false;
  // Up to 4 photos, first = cover. _photosTouched distinguishes
  // "user changed the set" from "existing photos not loaded yet",
  // so an edit submit never wipes photos it could not load.
  List<Uint8List> _photos = [];
  bool _photosTouched = false;
  bool _readingPhotos = false, _photoError = false, _picking = false;
  int _capacity = 1;
  bool _groupActivity = false;
  // Optional community tag: only communities the poster joined.
  String _communityId = '';
  String _communityName = '';

  /// 'community' (members only, the default when posting into a
  /// community) or 'public' (general feed). Irrelevant without a
  /// community: those listings are always public.
  String _visibility = 'community';
  List<CommunityModel> _joinedCommunities = const [];
  bool _repeatWeekly = false;

  // Draft autosave (new listings only) + inline validation.
  Timer? _draftTimer;
  SharedPreferences? _prefs;
  bool _draftRestored = false;
  bool _draftChecked = false;
  bool _published = false;

  /// Listing created by a submit whose photo upload then failed;
  /// retrying reuses it instead of creating a duplicate.
  RequestModel? _createdListing;
  bool _titleTouched = false;
  bool _descTouched = false;
  bool _submitAttempted = false;

  int _step = 0;
  bool get _guided => widget.guided && _isNew;

  void _moveTo(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
  }

  void _advance() {
    if (_step == 0 &&
        (!isListingTitleValid(_title.text) ||
            !isListingDescriptionValid(_desc.text))) {
      setState(() {
        _titleTouched = _descTouched = true;
      });
      return;
    }
    if (_step == 1 && _place == null) {
      setState(() => _placeTouched = true);
      return;
    }
    _moveTo(_step + 1);
  }

  DateTime? _date;
  String get _stamp =>
      _groupActivity && _date != null ? eventStamp(_date!) : '';
  String get _description => _stamp + _desc.text.trim();

  Widget _scheduleField(AppLocalizations t) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today_rounded),
                  label:
                      Text(_date == null ? t.eventSchedule : _stamp.trim()))),
          if (_date != null)
            IconButton(
                tooltip: t.commonClose,
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _date = null)),
        ]),
        Text(t.eventLocal),
      ]);
  Future<void> _pickDate() async {
    final now = DateTime.now();
    final last =
        widget.existing?.expiresAt ?? now.add(Duration(days: _validDays));
    if (last.isBefore(now)) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.eventInvalid)));
      return;
    }
    final day = await showDatePicker(
        context: context,
        firstDate: now,
        lastDate: last,
        initialDate:
            _date != null && _date!.isAfter(now) && _date!.isBefore(last)
                ? _date
                : now);
    if (day == null || !mounted) return;
    final time = await showTimePicker(
        context: context,
        initialTime: _date == null
            ? const TimeOfDay(hour: 18, minute: 0)
            : TimeOfDay.fromDateTime(_date!));
    if (time == null || !mounted) return;
    final start =
        DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (!start.isAfter(DateTime.now()) || start.isAfter(last)) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.eventInvalid)));
      return;
    }
    setState(() => _date = start);
  }

  bool get _isNew => widget.existing == null;
  late final String _draftKey;
  String get _initialSkill => kSkillCategory.containsKey(widget.initialSkill)
      ? widget.initialSkill!
      : '';

  /// People already selected into this listing: kind/capacity
  /// changes would strand them, so both lock until selection is
  /// removed in My Listings.
  bool get _selectionLocked => (widget.existing?.acceptedCount ?? 0) > 0;
  bool get _showTitleError =>
      (_titleTouched || _submitAttempted) && !isListingTitleValid(_title.text);
  bool get _showDescError =>
      (_descTouched || _submitAttempted) &&
      !isListingDescriptionValid(_desc.text);

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? widget.copyFrom;
    // Keep drafts scoped to the signed-in account, including the general form.
    final uid =
        DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();
    _draftKey = widget.idea != null
        ? '${kListingDraftPrefsKey}_idea_${uid}_${widget.idea!.id}'
        : widget.event
            ? '${kListingDraftPrefsKey}_event_$uid'
            : _initialSkill.isEmpty
                ? '${kListingDraftPrefsKey}_general_$uid'
                : '${kListingDraftPrefsKey}_arrival_${uid}_$_initialSkill';
    _title = TextEditingController(text: e?.title ?? '');
    _date = e?.isGroup == true ? eventStart(e!.description) : null;
    _desc = TextEditingController(
        text: _date == null ? e?.description ?? '' : eventBody(e!.description));
    if (widget.copyFrom != null) _date = null;
    _reward = TextEditingController(text: e?.rewardNote ?? '');
    _category = e?.offerCategory ??
        kSkillCategory[widget.initialSkill] ??
        (widget.event ? 'social' : kCategories.first);
    _subcategory = e?.subcategory ?? _initialSkill;
    _capacity = e?.capacity ?? (widget.event ? 6 : 1);
    _groupActivity = e?.isGroup ?? widget.event;
    _repeatWeekly = widget.existing?.repeatWeekly ?? false;
    _kind = e?.kind ?? (widget.startWithOffer ? 'offer' : 'request');
    _communityId = e?.communityId ?? '';
    _communityName = e?.communityName ?? '';
    _visibility = e?.visibility ?? 'community';
    _loadJoinedCommunities();
    if (widget.existing?.hasPhoto == true) _loadExistingPhoto();
    // No silent default city: a new listing starts with the
    // profile city only when one is really set (demo profile, or
    // the signed-in profile loaded below); otherwise the user
    // picks explicitly and validation asks for it.
    _place = e != null
        ? (e.city.isEmpty
            ? null
            : placeFromStored(
                city: e.city,
                countryCode: e.countryCode,
                latitude: e.latitude,
                longitude: e.longitude,
                label: e.locationLabel,
              ))
        : (DemoStore.instance.demoMode &&
                DemoStore.instance.profileCity.isNotEmpty
            ? placeFromStored(
                city: DemoStore.instance.profileCity,
                countryCode: DemoStore.instance.profileCountryCode,
                latitude: DemoStore.instance.profileLatitude,
                longitude: DemoStore.instance.profileLongitude,
                label: DemoStore.instance.profileLocation,
              )
            : null);
    if (e == null && !DemoStore.instance.demoMode) {
      _loadProfilePlace();
    }
    _validDays = defaultValidDaysFor(_kind);
    if (e == null) {
      _restoreDraft();
      for (final c in [_title, _desc, _reward]) {
        c.addListener(_scheduleDraftSave);
      }
    }
    if (e != null && !_isNew) {
      final remaining = e.expiresAt.difference(DateTime.now()).inDays + 1;
      final options = validDayOptionsFor(_kind);
      _validDays =
          options.firstWhere((d) => d >= remaining, orElse: () => options.last);
    }
  }

  Future<void> _loadJoinedCommunities() async {
    try {
      final uid = DemoStore.instance.demoMode
          ? DemoStore.demoUid
          : currentFirebaseUid();
      if (uid.isEmpty) return;
      final all = ref.read(joinedGroupsProvider(uid)).asData?.value ??
          await ref.read(communityRepositoryProvider).watchJoined(uid).first;
      if (!mounted) return;
      setState(() {
        _joinedCommunities = all.where((c) => c.isMember(uid)).toList();
        // Keep the stored name fresh when still a member.
        for (final c in _joinedCommunities) {
          if (c.id == _communityId) _communityName = c.name;
        }
      });
    } catch (_) {}
  }

  /// Restores an autosaved draft into a fresh form. Skipped if
  /// the user already started typing before prefs loaded, and
  /// never applied when editing an existing listing.
  /// Real mode: prefill the city from the signed-in profile (not
  /// the demo store, whose seed city is Eindhoven).
  Future<void> _loadProfilePlace() async {
    try {
      final uid = currentFirebaseUid();
      if (uid.isEmpty) return;
      final user = await ref.read(userRepositoryProvider).getUser(uid);
      if (!mounted || user == null || user.city.isEmpty) return;
      if (_place != null || _placeTouched) return;
      setState(() {
        _place = placeFromStored(
          city: user.city,
          countryCode: user.countryCode,
          latitude: user.latitude,
          longitude: user.longitude,
          label: user.locationLabel,
        );
      });
    } catch (_) {}
  }

  Future<void> _restoreDraft() async {
    _prefs = await SharedPreferences.getInstance();
    final draft = ListingDraft.decode(_prefs!.getString(_draftKey));
    _draftChecked = true;
    if (!mounted) return;
    if (_title.text.isNotEmpty ||
        _desc.text.isNotEmpty ||
        _reward.text.isNotEmpty) {
      return;
    }
    if (draft == null) {
      final idea = widget.idea;
      if (idea != null && !_placeTouched && !_titleTouched && !_descTouched) {
        _applyTemplate(idea, AppLocalizations.of(context)!);
      }
      return;
    }
    setState(() {
      _title.text = draft.title;
      _date = draft.groupActivity ? eventStart(draft.description) : null;
      _desc.text =
          _date == null ? draft.description : eventBody(draft.description);
      _reward.text = draft.rewardNote;
      _kind = draft.kind;
      if (kCategories.contains(draft.category)) {
        _category = draft.category;
        _subcategory =
            (kSubSkills[_category] ?? const []).contains(draft.subcategory)
                ? draft.subcategory
                : '';
      }
      _capacity = draft.capacity;
      _groupActivity = draft.groupActivity;
      _repeatWeekly = draft.repeatWeekly;
      _communityId = draft.communityId;
      _communityName = _joinedCommunities
              .where((c) => c.id == _communityId)
              .firstOrNull
              ?.name ??
          draft.communityName;
      _visibility = draft.visibility;
      _validDays = validDayOptionsFor(_kind).contains(draft.validDays)
          ? draft.validDays
          : defaultValidDaysFor(_kind);
      if (draft.city.isNotEmpty) {
        _place = placeFromStored(
          city: draft.city,
          countryCode: draft.countryCode,
          latitude: draft.latitude,
          longitude: draft.longitude,
          label: draft.areaLabel.isEmpty ? draft.city : draft.areaLabel,
        );
      }
      _draftRestored = true;
    });
  }

  ListingDraft _currentDraft() => ListingDraft(
        title: _title.text,
        description: _stamp + _desc.text,
        rewardNote: _reward.text,
        category: _category,
        subcategory: _subcategory,
        kind: _kind,
        capacity: _capacity,
        groupActivity: _groupActivity,
        validDays: _validDays,
        repeatWeekly: _repeatWeekly,
        city: _place?.city ?? '',
        areaLabel: _place?.areaLabel ?? '',
        communityId: _communityId,
        communityName: _communityName,
        visibility: _visibility,
        countryCode: _place?.countryCode ?? '',
        latitude: _place?.latitude,
        longitude: _place?.longitude,
      );

  void _scheduleDraftSave() {
    if (!_isNew || _published) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), _saveDraft);
  }

  Future<void> _saveDraft() async {
    if (!_isNew || _published) return;
    final draft = _currentDraft();
    _prefs ??= await SharedPreferences.getInstance();
    if (draft.isEmpty) {
      await _prefs!.remove(_draftKey);
    } else {
      await _prefs!.setString(_draftKey, draft.encode());
    }
  }

  Future<void> _clearDraft() async {
    if (widget.copyFrom != null) return;
    _draftTimer?.cancel();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.remove(_draftKey);
  }

  Future<void> _discardDraft() async {
    await _clearDraft();
    if (!mounted) return;
    setState(() {
      // Full reset, not just the text fields: kind/category/
      // capacity/date/photo/place return to fresh-form defaults.
      _title.clear();
      _desc.clear();
      _reward.clear();
      _kind = widget.startWithOffer ? 'offer' : 'request';
      _category = kSkillCategory[_initialSkill] ??
          (widget.event ? 'social' : kCategories.first);
      _subcategory = _initialSkill;
      _capacity = widget.event ? 6 : 1;
      _date = null;
      _groupActivity = widget.event;
      _repeatWeekly = false;
      _validDays = defaultValidDaysFor(_kind);
      _photos = [];
      _photosTouched = false;
      _createdListing = null;
      _communityId = '';
      _communityName = '';
      _visibility = 'community';
      _place = (DemoStore.instance.demoMode &&
              DemoStore.instance.profileCity.isNotEmpty)
          ? placeFromStored(
              city: DemoStore.instance.profileCity,
              countryCode: DemoStore.instance.profileCountryCode,
              latitude: DemoStore.instance.profileLatitude,
              longitude: DemoStore.instance.profileLongitude,
              label: DemoStore.instance.profileLocation,
            )
          : null;
      _placeTouched = false;
      _draftRestored = false;
      _titleTouched = false;
      _descTouched = false;
      _submitAttempted = false;
    });
  }

  @override
  void dispose() {
    // Flush a pending autosave so closing the dialog mid-typing
    // keeps the draft; a published listing clears it instead.
    if (_isNew && !_published && (_draftTimer?.isActive ?? false)) {
      _draftTimer!.cancel();
      _saveDraft();
    } else {
      _draftTimer?.cancel();
    }
    _title.dispose();
    _desc.dispose();
    _reward.dispose();
    super.dispose();
  }

  Future<void> _loadExistingPhoto() async {
    final e = widget.existing;
    if (e == null || !e.hasPhoto || _readingPhotos) return;
    setState(() {
      _readingPhotos = true;
      _photoError = false;
    });
    try {
      final photos = await ref.read(photoRepositoryProvider).getPhotos(e.id);
      if (!mounted) return;
      setState(() {
        if (photos.length < e.photoCount) {
          _photoError = true;
        } else {
          _photos = List.of(photos);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _photoError = true);
    } finally {
      if (mounted) setState(() => _readingPhotos = false);
    }
  }

  Future<void> _pickPhoto() async {
    if (_picking ||
        _busy ||
        _readingPhotos ||
        _photoError ||
        _photos.length >= kMaxListingPhotos) {
      return;
    }
    final t = AppLocalizations.of(context)!;
    setState(() => _picking = true);
    try {
      final remaining = kMaxListingPhotos - _photos.length;
      final picker = ImagePicker();
      final files = <XFile>[];
      if (kIsWeb && remaining > 1) {
        files.addAll(await picker.pickMultiImage(
            maxWidth: 1200,
            maxHeight: 1200,
            imageQuality: 72,
            requestFullMetadata: false));
      } else {
        final file = await picker.pickImage(
            source: ImageSource.gallery,
            maxWidth: 1200,
            maxHeight: 1200,
            imageQuality: 72,
            requestFullMetadata: false);
        if (file != null) files.add(file);
      }
      if (!mounted || files.isEmpty) return;
      final next = [..._photos];
      var total = next.fold<int>(0, (n, b) => n + b.length);
      bool skipped = files.length > remaining;
      for (final f in files.take(remaining)) {
        try {
          final bytes = await f.readAsBytes();
          if (!mounted) return;
          if (bytes.isEmpty ||
              bytes.length > 300000 ||
              total + bytes.length > kMaxListingPhotosBytes ||
              next.any((b) => listEquals(b, bytes))) {
            skipped = true;
            continue;
          }
          final image = await decodeImageFromList(bytes);
          image.dispose();
          total += bytes.length;
          next.add(bytes);
        } catch (_) {
          skipped = true;
        }
      }
      if (!mounted) return;
      if (next.length != _photos.length) {
        setState(() {
          _photos = next;
          _photosTouched = true;
        });
      }
      if (skipped) _snackPhoto(t.photoSkip);
    } catch (_) {
      if (mounted) _snackPhoto(t.actionFailedRetry);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _snackPhoto(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Template picker: ready-made common requests/offers. Tapping
  /// one prefills the form; the user edits before publishing.
  Future<void> _pickTemplate() async {
    final l10n = AppLocalizations.of(context)!;
    final template = await showModalBottomSheet<ListingTemplate>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.templatePickerTitle,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textOf(ctx))),
              const SizedBox(height: 4),
              Text(l10n.templatePickerHint,
                  style:
                      TextStyle(fontSize: 12.5, color: AppColors.mutedOf(ctx))),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: kListingTemplates.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final t = kListingTemplates[i];
                    final style = categoryStyle(t.category);
                    return ListTile(
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: AppColors.borderOf(ctx))),
                      tileColor: AppColors.surfaceOf(ctx),
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.softOf(ctx),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(style.icon, color: style.color, size: 20),
                      ),
                      title: Text(t.title(l10n),
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        t.kind == 'offer' ? l10n.kindOffer : l10n.kindRequest,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.pop(ctx, t),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (template == null || !mounted) return;
    if (_title.text.trim().isNotEmpty || _desc.text.trim().isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.templateReplaceTitle),
          content: Text(l10n.templateReplaceBody),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.commonCancel)),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.templatePickerTitle)),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    _applyTemplate(template, l10n);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.templateAppliedSnack)));
  }

  void _applyTemplate(ListingTemplate template, AppLocalizations l10n) {
    setState(() {
      _kind = template.kind;
      _category = template.category;
      _subcategory = template.subcategory;
      _title.text = template.title(l10n);
      _date = null;
      _desc.text = template.description(l10n);
      _capacity = template.capacity;
      _groupActivity = template.groupActivity;
      _validDays = template.validDays;
      _repeatWeekly = template.repeatWeekly;
      _titleTouched = false;
      _descTouched = false;
    });
  }

  Widget _review(AppLocalizations t) {
    final restricted = _communityId.isNotEmpty && _visibility == 'community';
    return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: feedSurface(context),
            border: Border.all(color: AppColors.borderOf(context)),
            borderRadius: BorderRadius.circular(20)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(t.listingPreview,
                    style: TextStyle(
                        color: AppColors.primaryOf(context),
                        fontWeight: FontWeight.w800))),
            IconButton(
                tooltip: t.listingStepDetails,
                onPressed: _busy ? null : () => _moveTo(0),
                icon: const Icon(Icons.edit_outlined, size: 20))
          ]),
          if (_photos.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: Image.memory(_photos.first,
                        height: 152, fit: BoxFit.cover))),
          Row(children: [
            if (_photos.isEmpty) ...[
              CategoryArt(_category, size: 54),
              const SizedBox(width: 10)
            ],
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(
                      [
                        _kind == 'offer' ? t.filterOffers : t.filterRequests,
                        t.durationDays(_validDays)
                      ].join(' · '),
                      style: TextStyle(
                          fontSize: 12, color: AppColors.mutedOf(context))),
                  Text(_title.text.trim(),
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                          color: feedForeground(context),
                          height: 1.25))
                ]))
          ]),
          const SizedBox(height: 8),
          Text(_description, style: const TextStyle(height: 1.4)),
          if (_reward.text.trim().isNotEmpty)
            Text(_reward.text.trim(),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          const Divider(height: 22),
          Row(children: [
            const Icon(Icons.location_on_outlined, size: 18),
            const SizedBox(width: 6),
            Expanded(
                child: Text([
              _place?.areaLabel ?? '',
              _subcategory.isEmpty
                  ? localizedCategory(context, _category)
                  : localizedSkill(context, _subcategory)
            ].join(' · '))),
            IconButton(
                tooltip: t.listingStepPlace,
                onPressed: _busy ? null : () => _moveTo(1),
                icon: const Icon(Icons.edit_outlined, size: 19))
          ]),
          Row(children: [
            Icon(restricted ? Icons.lock_outline : Icons.public_rounded,
                size: 18),
            const SizedBox(width: 6),
            Expanded(
                child: Text(
                    [
                      restricted
                          ? t.visibilityCommunityOnly
                          : t.visibilityPublic,
                      if (_communityName.isNotEmpty) _communityName
                    ].join(' · '),
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryOf(context))))
          ])
        ]));
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    if (_busy || _picking) return;
    if (_isNew &&
        _communityId.isNotEmpty &&
        !_joinedCommunities.any((c) => c.id == _communityId)) {
      _snackPhoto(l10n.listingCommunityHint);
      await _loadJoinedCommunities();
      return;
    }
    if (!isListingTitleValid(_title.text) ||
        !isListingDescriptionValid(_desc.text) ||
        _place == null) {
      // Inline errors under the fields say exactly what is short.
      setState(() => _submitAttempted = true);
      return;
    }
    if (_groupActivity &&
        _date != null &&
        (!_date!.isAfter(DateTime.now()) ||
            _date!.isAfter(widget.existing?.expiresAt ??
                DateTime.now().add(Duration(days: _validDays))))) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.eventInvalid)));
      return;
    }
    if (_description.characters.length > 2000) {
      _moveTo(0);
      return;
    }
    final place = _place!;
    setState(() => _busy = true);
    final demo = ref.read(demoModeProvider);
    final store = DemoStore.instance;
    final fireUser = demo ? null : currentFirebaseUser();
    final uid = demo ? DemoStore.demoUid : (fireUser?.uid ?? '');
    final name = demo
        ? store.profileName
        : (fireUser?.displayName ?? AppLocalizations.of(context)!.userFallback);
    if (uid.isEmpty ||
        (widget.copyFrom != null && widget.copyFrom!.ownerId != uid)) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.signInRequired)),
      );
      return;
    }
    final repo = ref.read(requestRepositoryProvider);
    final photoRepo = ref.read(photoRepositoryProvider);
    try {
      final existing = widget.existing;
      if (existing != null) {
        if (_photosTouched) {
          if (_photos.isEmpty) {
            await photoRepo.deletePhoto(existing.id);
          } else {
            await photoRepo.setPhotos(existing.id, uid, _photos);
          }
        }
        await repo.updateRequest(existing.copyWith(
          // Preserve photos when the set was not touched (existing
          // bytes may not have loaded yet).
          photoCount: _photosTouched ? _photos.length : existing.photoCount,
          title: _title.text.trim(),
          description: _description,
          offerCategory: _category,
          subcategory: _subcategory,
          kind: _kind,
          capacity: _capacity,
          groupActivity: _groupActivity,
          repeatWeekly: _repeatWeekly && (_kind == 'offer' || _groupActivity),
          repeatDays: _validDays,
          locationLabel: place.areaLabel,
          countryCode: place.countryCode,
          city: place.city,
          latitude: place.latitude,
          longitude: place.longitude,
          rewardNote: _reward.text.trim(),
          communityId: _communityId,
          communityName: _communityId.isEmpty ? '' : _communityName,
          // Moving a listing into a community makes it
          // community-only (the posting default); moving it out
          // makes it public. Unchanged community keeps the
          // existing visibility.
          visibility: _communityId.isEmpty ? 'public' : _visibility,
          // Editing must not silently extend expiry; republish does.
          expiresAt: existing.expiresAt,
        ));
      } else {
        if (_createdListing == null &&
            !await RateLimiter.tryAcquire('listings', kListingLimit)) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l10n.rateLimitReached)));
          return;
        }
        // Retry-safe: if a previous submit created the listing
        // but the photo upload failed, reuse that listing instead
        // of creating a duplicate.
        var created = _createdListing ??
            await repo.createRequest(
              ownerId: uid,
              ownerName: name,
              title: _title.text.trim(),
              description: _description,
              offerCategory: _category,
              subcategory: _subcategory,
              kind: _kind,
              capacity: _capacity,
              groupActivity: _groupActivity,
              repeatWeekly:
                  _repeatWeekly && (_kind == 'offer' || _groupActivity),
              validDays: _validDays,
              locationLabel: place.areaLabel,
              countryCode: place.countryCode,
              city: place.city,
              latitude: place.latitude,
              longitude: place.longitude,
              rewardNote: _reward.text.trim(),
              communityId: _communityId,
              communityName: _communityId.isEmpty ? '' : _communityName,
              visibility: _communityId.isEmpty ? 'public' : _visibility,
              ownerVerified: demo ? false : (fireUser?.emailVerified ?? false),
            );
        final reused = _createdListing != null;
        _createdListing = created;
        if (!reused) {
          // A retry is only for the already published listing.
          _published = true;
          await _clearDraft();
        }
        if (reused) {
          // Fields may have been edited between attempts; sync
          // them onto the already-created listing.
          created = created.copyWith(
            title: _title.text.trim(),
            description: _description,
            offerCategory: _category,
            subcategory: _subcategory,
            kind: _kind,
            capacity: _capacity,
            groupActivity: _groupActivity,
            locationLabel: place.areaLabel,
            countryCode: place.countryCode,
            city: place.city,
            latitude: place.latitude,
            longitude: place.longitude,
            rewardNote: _reward.text.trim(),
            communityId: _communityId,
            communityName: _communityId.isEmpty ? '' : _communityName,
            visibility: _communityId.isEmpty ? 'public' : _visibility,
            repeatWeekly: _repeatWeekly && (_kind == 'offer' || _groupActivity),
            repeatDays: _validDays,
          );
          await repo.updateRequest(created);
          _createdListing = created;
        }
        if (_photos.isNotEmpty) {
          try {
            await photoRepo.setPhotos(created.id, uid, _photos);
            await repo
                .updateRequest(created.copyWith(photoCount: _photos.length));
          } catch (_) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(l10n.photoUploadFailedRetry)));
            return;
          }
        }
      }
      if (_isNew) {
        _published = true;
        await _clearDraft();
      }
      if (!mounted) return;
      if (_isNew && _createdListing != null) {
        widget.onPublished?.call(_createdListing!);
      }
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text(AppLocalizations.of(context)!.saveError(e.toString()))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final labels = [
      t.listingStepDetails,
      t.listingStepPlace,
      t.listingStepShare
    ];
    final next = _guided && _step < 2;
    final back = _guided && _step > 0;
    final isEdit = widget.existing != null;
    // Autosave hook: every state change rebuilds, so a debounced
    // save scheduled here captures text, chips and pickers alike.
    // Guarded until the restore check finished so an empty fresh
    // form cannot erase a stored draft before it is read.
    if (_isNew && _draftChecked) _scheduleDraftSave();
    return PopScope(
      canPop: !_busy && !back,
      onPopInvokedWithResult: (popped, result) {
        if (!popped && !_busy && back) _moveTo(_step - 1);
      },
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        constraints: const BoxConstraints(maxWidth: 620),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: AppColors.surfaceOf(context),
        child: Padding(
          padding:
              EdgeInsets.all(MediaQuery.sizeOf(context).width < 420 ? 14 : 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(
              children: [
                CategoryArt(_category, size: 54),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    isEdit
                        ? AppLocalizations.of(context)!.editListingTitle
                        : widget.event
                            ? t.eventCreate
                            : (_kind == 'offer'
                                ? AppLocalizations.of(context)!.newOfferTitle
                                : AppLocalizations.of(context)!
                                    .newRequestTitle),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textOf(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded,
                      color: AppColors.mutedOf(context)),
                ),
              ],
            ),
            if (_guided) ...[
              const SizedBox(height: 12),
              Row(children: [
                Text('${_step + 1} / 3',
                    style: TextStyle(
                        color: AppColors.primaryOf(context),
                        fontSize: 13,
                        fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(labels[_step],
                        style: TextStyle(
                            color: feedForeground(context),
                            fontWeight: FontWeight.w700))),
              ]),
              const SizedBox(height: 9),
              Row(children: [
                for (int i = 0; i < 3; i++)
                  Expanded(
                      child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 4,
                    margin: EdgeInsets.only(right: i == 2 ? 0 : 6),
                    decoration: BoxDecoration(
                        color: i <= _step
                            ? AppColors.primaryOf(context)
                            : AppColors.borderOf(context),
                        borderRadius: BorderRadius.circular(4)),
                  )),
              ]),
            ],
            Flexible(
                child: SingleChildScrollView(
              key: ValueKey(_step),
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_guided || _step == 0) ...[
                      if (widget.copyFrom != null)
                        Container(
                          margin: const EdgeInsets.only(top: 10, bottom: 6),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color:
                                AppColors.primaryOf(context).withOpacity(.09),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.copy_rounded,
                                    size: 18,
                                    color: AppColors.primaryOf(context)),
                                const SizedBox(width: 10),
                                Expanded(
                                    child: Text(t.republishHint,
                                        style: TextStyle(
                                            fontSize: 13,
                                            height: 1.4,
                                            color: AppColors.textOf(context)))),
                              ]),
                        ),
                      if (_draftRestored) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withOpacity(0.10),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Row(children: [
                                const Icon(Icons.drafts_rounded,
                                    size: 17, color: AppColors.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    AppLocalizations.of(context)!
                                        .listingDraftRestored,
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textOf(context)),
                                  ),
                                ),
                              ]),
                              TextButton(
                                onPressed: _discardDraft,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.primary,
                                ),
                                child: Text(
                                    AppLocalizations.of(context)!.discardDraft),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_guided && widget.event && !_repeatWeekly)
                        _scheduleField(t),
                      if (_isNew &&
                          !widget.event &&
                          widget.copyFrom == null) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _pickTemplate,
                            icon: const Icon(Icons.auto_awesome_rounded,
                                size: 18),
                            label: Text(AppLocalizations.of(context)!
                                .templatePickerTitle),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: AppColors.softOf(context),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            for (final option in [
                              (
                                'request',
                                AppLocalizations.of(context)!.kindRequest,
                                Icons.front_hand_rounded
                              ),
                              (
                                'offer',
                                AppLocalizations.of(context)!.kindOffer,
                                Icons.volunteer_activism_rounded
                              ),
                            ])
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: _kind == option.$1,
                                  enabled: !_selectionLocked,
                                  label: option.$2,
                                  child: GestureDetector(
                                    onTap: _selectionLocked
                                        ? null
                                        : () => setState(() {
                                              _kind = option.$1;
                                              // Unlimited is offers-only.
                                              if (_kind != 'offer' &&
                                                  _capacity == 0) {
                                                _capacity = 1;
                                              }
                                              if (!validDayOptionsFor(_kind)
                                                  .contains(_validDays)) {
                                                _validDays =
                                                    defaultValidDaysFor(_kind);
                                              }
                                            }),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 200),
                                      constraints:
                                          const BoxConstraints(minHeight: 44),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 11),
                                      decoration: BoxDecoration(
                                        color: _kind == option.$1
                                            ? Colors.white
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(11),
                                        boxShadow: _kind == option.$1
                                            ? [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withOpacity(0.08),
                                                  blurRadius: 8,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ]
                                            : null,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          if (MediaQuery.sizeOf(context)
                                                  .width >=
                                              460) ...[
                                            Icon(option.$3,
                                                size: 17,
                                                color: _kind == option.$1
                                                    ? AppColors.primary
                                                    : AppColors.mutedOf(
                                                        context)),
                                            const SizedBox(width: 7),
                                          ],
                                          Flexible(
                                              child: Text(
                                            option.$2,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: _kind == option.$1
                                                  ? AppColors.primary
                                                  : AppColors.mutedOf(context),
                                            ),
                                          )),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _title,
                        maxLength: 120,
                        onChanged: (_) => setState(() => _titleTouched = true),
                        decoration: InputDecoration(
                          labelText:
                              AppLocalizations.of(context)!.requestTitleLabel,
                          prefixIcon: Icon(Icons.title_rounded,
                              color: AppColors.mutedOf(context)),
                          errorText: _showTitleError
                              ? AppLocalizations.of(context)!
                                  .titleTooShort(kMinListingTitleLength)
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _desc,
                        maxLines: 3,
                        maxLength: 2000 - _stamp.length,
                        onChanged: (_) => setState(() => _descTouched = true),
                        decoration: InputDecoration(
                          labelText: AppLocalizations.of(context)!
                              .requestDescriptionLabel,
                          helperText: switch (_subcategory) {
                            'conversation_practice' => t.practiceHint,
                            'furniture_assembly' => t.assemblyHint,
                            'bike_repair' => t.bikeHint,
                            'walking_buddy' => t.walkHint,
                            _ => widget.event ? null : t.eventDateInTextHint,
                          },
                          helperMaxLines: 3,
                          prefixIcon: Icon(Icons.notes_rounded,
                              color: AppColors.mutedOf(context)),
                          errorText: _showDescError
                              ? AppLocalizations.of(context)!
                                  .descriptionTooShort(
                                      kMinListingDescriptionLength)
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _reward,
                        maxLength: 200,
                        decoration: InputDecoration(
                          labelText:
                              AppLocalizations.of(context)!.rewardNoteLabel,
                          prefixIcon: Icon(Icons.card_giftcard_rounded,
                              color: AppColors.mutedOf(context)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_readingPhotos)
                        const LinearProgressIndicator()
                      else if (_photoError)
                        Column(children: [
                          Text(t.photoReadError),
                          TextButton.icon(
                              onPressed: _loadExistingPhoto,
                              icon: const Icon(Icons.refresh),
                              label: Text(t.commonRetry))
                        ])
                      else
                        ListingGalleryEditor(
                            photos: _photos,
                            isNew: _isNew,
                            busy: _picking || _busy,
                            pick: _pickPhoto,
                            change: (next) => setState(() {
                                  _photos = next;
                                  _photosTouched = true;
                                })),
                    ],
                    if (!_guided || _step == 1) ...[
                      const SizedBox(height: 14),
                      Text(
                        AppLocalizations.of(context)!.category,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.mutedOf(context)),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: kCategories.map((c) {
                          final style = categoryStyle(c);
                          final selected = _category == c;
                          return ChoiceChip(
                            label: Text(localizedCategory(context, c)),
                            avatar: Icon(style.icon,
                                size: 15,
                                color: selected ? Colors.white : style.color),
                            selected: selected,
                            selectedColor: AppColors.primary,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: selected
                                  ? Colors.white
                                  : AppColors.textOf(context),
                            ),
                            backgroundColor: AppColors.softOf(context),
                            side: BorderSide(
                                color: selected
                                    ? AppColors.primary
                                    : Colors.transparent),
                            onSelected: (_) => setState(() {
                              _category = c;
                              _subcategory = '';
                            }),
                          );
                        }).toList(),
                      ),
                      if ((kSubSkills[_category] ?? const []).isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          AppLocalizations.of(context)!.subCategoryLabel,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.mutedOf(context)),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: kSubSkills[_category]!.map((s) {
                            final selected = _subcategory == s;
                            return ChoiceChip(
                              label: Text(localizedSkill(context, s)),
                              selected: selected,
                              selectedColor: AppColors.primary,
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? Colors.white
                                    : AppColors.textOf(context),
                              ),
                              backgroundColor: AppColors.softOf(context),
                              side: BorderSide(
                                  color: selected
                                      ? AppColors.primary
                                      : Colors.transparent),
                              onSelected: (v) =>
                                  setState(() => _subcategory = v ? s : ''),
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 12),
                      PlacePicker(
                        key: ValueKey('place-${_place?.id ?? 'none'}'),
                        initialPlace: _place,
                        errorText: (_placeTouched || _submitAttempted) &&
                                _place == null
                            ? AppLocalizations.of(context)!.placeRequired
                            : null,
                        onChanged: (p) => setState(() {
                          _place = p;
                          _placeTouched = true;
                        }),
                      ),
                    ],
                    if (!_guided || _step == 2) ...[
                      if (_guided) _review(t),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _communityId,
                        decoration: InputDecoration(
                          labelText:
                              AppLocalizations.of(context)!.listingCommunity,
                          helperText: AppLocalizations.of(context)!
                              .listingCommunityHint,
                          helperMaxLines: 2,
                          prefixIcon: const Icon(Icons.groups_outlined),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(AppLocalizations.of(context)!
                                .listingCommunityNone),
                          ),
                          // A community the poster has since left stays
                          // selectable as-is so editing never drops the tag
                          // silently (rules grandfather an unchanged tag).
                          if (_communityId.isNotEmpty &&
                              !_joinedCommunities
                                  .any((c) => c.id == _communityId))
                            DropdownMenuItem(
                              value: _communityId,
                              child: Text(_communityName),
                            ),
                          for (final c in _joinedCommunities)
                            DropdownMenuItem(value: c.id, child: Text(c.name)),
                        ],
                        onChanged: (v) => setState(() {
                          final previous = _communityId;
                          _communityId = v ?? '';
                          if (_communityId.isNotEmpty &&
                              _communityId != previous &&
                              _communityId != widget.existing?.communityId) {
                            // Posting into a (new) community defaults to
                            // community-only; the user can switch below.
                            _visibility = 'community';
                          }
                          _communityName = _joinedCommunities
                                  .where((c) => c.id == _communityId)
                                  .map((c) => c.name)
                                  .firstOrNull ??
                              (_communityId.isEmpty ? '' : _communityName);
                        }),
                      ),
                      if (_communityId.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            AppLocalizations.of(context)!.listingVisibility,
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textOf(context)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              avatar: const Icon(Icons.lock_rounded, size: 16),
                              label: Text(AppLocalizations.of(context)!
                                  .visibilityCommunityOnly),
                              selected: _visibility == 'community',
                              onSelected: (_) =>
                                  setState(() => _visibility = 'community'),
                            ),
                            ChoiceChip(
                              avatar:
                                  const Icon(Icons.public_rounded, size: 16),
                              label: Text(AppLocalizations.of(context)!
                                  .visibilityPublic),
                              selected: _visibility == 'public',
                              onSelected: (_) =>
                                  setState(() => _visibility = 'public'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _visibility == 'community'
                              ? AppLocalizations.of(context)!
                                  .visibilityCommunityHint
                              : AppLocalizations.of(context)!
                                  .visibilityPublicHint,
                          style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: AppColors.mutedOf(context)),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _kind == 'offer'
                                ? AppLocalizations.of(context)!
                                    .capacityOfferLabel
                                : AppLocalizations.of(context)!
                                    .capacityNeedLabel,
                            style: TextStyle(
                                color: AppColors.textOf(context),
                                fontWeight: FontWeight.w600),
                          ),
                          Text(
                            _capacity == 0
                                ? AppLocalizations.of(context)!
                                    .capacityUnlimitedHint
                                : AppLocalizations.of(context)!.capacityHint,
                            style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.mutedOf(context)),
                          ),
                          Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (_kind == 'offer')
                                  ChoiceChip(
                                    avatar: const Icon(
                                        Icons.all_inclusive_rounded,
                                        size: 16),
                                    label: Text(AppLocalizations.of(context)!
                                        .capacityUnlimited),
                                    selected: _capacity == 0,
                                    onSelected: _selectionLocked
                                        ? null
                                        : (v) => setState(
                                            () => _capacity = v ? 0 : 1),
                                  ),
                                IconButton(
                                  tooltip: AppLocalizations.of(context)!
                                      .decreaseCapacity,
                                  onPressed:
                                      (!_selectionLocked && _capacity > 1)
                                          ? () => setState(() => _capacity--)
                                          : null,
                                  icon: const Icon(
                                      Icons.remove_circle_outline_rounded,
                                      color: AppColors.primary),
                                ),
                                Text(_capacity == 0 ? '∞' : '$_capacity',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textOf(context))),
                                IconButton(
                                  tooltip: AppLocalizations.of(context)!
                                      .increaseCapacity,
                                  onPressed: (!_selectionLocked &&
                                          _capacity >= 1 &&
                                          _capacity < 20)
                                      ? () => setState(() => _capacity++)
                                      : null,
                                  icon: const Icon(
                                      Icons.add_circle_outline_rounded,
                                      color: AppColors.primary),
                                ),
                              ]),
                        ],
                      ),
                      if (_selectionLocked)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.lock_outline_rounded,
                                  size: 15, color: AppColors.mutedOf(context)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  AppLocalizations.of(context)!
                                      .kindCapacityLocked,
                                  style: TextStyle(
                                      fontSize: 12,
                                      height: 1.35,
                                      color: AppColors.mutedOf(context)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _groupActivity,
                        onChanged: widget.event || _selectionLocked
                            ? null
                            : (v) => setState(() => _groupActivity = v),
                        title:
                            Text(AppLocalizations.of(context)!.groupActivity),
                        subtitle: Text(
                            AppLocalizations.of(context)!.groupActivityHint),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: 220,
                          child: DropdownButtonFormField<int>(
                            isExpanded: true,
                            initialValue: _validDays,
                            decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)!
                                    .durationLabel),
                            items: validDayOptionsFor(_kind)
                                .map((d) => DropdownMenuItem(
                                    value: d,
                                    child: Text(AppLocalizations.of(context)!
                                        .durationDays(d))))
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _validDays = v ?? _validDays),
                          ),
                        ),
                      ),
                      if (_groupActivity && !_repeatWeekly) ...[
                        _scheduleField(t),
                      ],
                      if ((_kind == 'offer' || _groupActivity) &&
                          _stamp.isEmpty)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _repeatWeekly,
                          onChanged: (v) => setState(() => _repeatWeekly = v),
                          title:
                              Text(AppLocalizations.of(context)!.repeatWeekly),
                          subtitle: Text(
                              AppLocalizations.of(context)!.repeatWeeklyHint),
                        ),
                    ],
                  ]),
            )),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : back
                            ? () => _moveTo(_step - 1)
                            : () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 10),
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(back ? t.listingBack : t.commonCancel),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy || _picking
                        ? null
                        : next
                            ? _advance
                            : _submit,
                    style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 10),
                        minimumSize: const Size.fromHeight(46)),
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : Text(
                            next
                                ? t.commonNext
                                : isEdit
                                    ? AppLocalizations.of(context)!.commonSave
                                    : _guided
                                        ? t.publishListing
                                        : t.create,
                            textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}
