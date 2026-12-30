import '../widgets/neighbour_card.dart';
import '../widgets/section_page.dart';
import '../widgets/elver_feed.dart';
import '../widgets/category_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/demo/demo_store.dart';
import '../../core/models/user_model.dart';
import '../../core/places.dart';
import '../../core/providers.dart';
import '../../core/taxonomy.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_style.dart';
import '../widgets/place_picker.dart';

class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key});
  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _bio = TextEditingController();
  final Set<String> _languages = {};
  Place? _place;
  final Set<String> _skills = {};
  bool _busy = false;
  bool _loaded = false;
  bool _failed = false;
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    UserModel? user;
    if (DemoStore.instance.demoMode) {
      user = DemoStore.instance.demoUser();
    } else {
      try {
        final uid = currentFirebaseUid();
        user = await ref.read(userRepositoryProvider).getUser(uid);
      } catch (_) {
        if (mounted) setState(() => _failed = true);
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _name.text = user?.name ??
          (DemoStore.instance.demoMode
              ? DemoStore.instance.profileName
              : currentFirebaseUser()?.displayName ?? '');
      // Email identity comes from the signed-in account in real
      // mode (never a stale/diverging profile field); demo uses
      // the demo profile value.
      _email.text = DemoStore.instance.demoMode
          ? (user?.email ?? DemoStore.instance.profileEmail)
          : (currentFirebaseUser()?.email ?? user?.email ?? '');
      _place = (user?.city.isNotEmpty ?? false)
          ? placeFromStored(
              city: user?.city,
              countryCode: user?.countryCode,
              latitude: user?.latitude,
              longitude: user?.longitude,
              label: user?.locationLabel,
            )
          : null;
      _bio.text = user?.bio ?? '';
      _languages
        ..clear()
        ..addAll(user?.languages ?? const []);
      _skills
        ..clear()
        ..addAll(user?.skills ?? const []);
      _loaded = true;
    });
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.enterYourName)),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      if (ref.read(demoModeProvider)) {
        DemoStore.instance.saveProfile(
          name: _name.text.trim(),
          email: _email.text.trim(),
          locationLabel: _place?.areaLabel ?? '',
          countryCode: _place?.countryCode ?? '',
          city: _place?.city ?? '',
          latitude: _place?.latitude,
          longitude: _place?.longitude,
          skills: _skills.toList(),
          bio: _bio.text.trim(),
          languages: _languages.toList(),
        );
      } else {
        final uid = currentFirebaseUid();
        final existing = await ref.read(userRepositoryProvider).getUser(uid) ??
            UserModel(uid: uid, name: _name.text.trim());
        await ref.read(userRepositoryProvider).saveUser(existing.copyWith(
              uid: uid,
              name: _name.text.trim(),
              email: currentFirebaseUser()?.email ?? _email.text.trim(),
              locationLabel: _place?.areaLabel ?? '',
              countryCode: _place?.countryCode ?? '',
              city: _place?.city ?? '',
              latitude: _place?.latitude,
              longitude: _place?.longitude,
              skills: _skills.toList(),
              bio: _bio.text.trim(),
              languages: _languages.toList(),
            ));
      }
      // Drop any cached live-name resolution for this user so
      // surfaces behind this screen re-resolve the new name.
      ref.invalidate(displayNameProvider(DemoStore.instance.demoMode
          ? DemoStore.demoUid
          : currentFirebaseUid()));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLocalizations.of(context)!.couldNotSaveRetry)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _name.dispose();
    _email.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final query = _query.text.toLowerCase().trim();
    final matches = {
      for (final cat in kCategoryCodes)
        cat: (kSubSkills[cat] ?? const <String>[])
            .where((s) =>
                localizedSkill(context, s).toLowerCase().contains(query) ||
                localizedCategory(context, cat).toLowerCase().contains(query))
            .toList()
    };
    return Scaffold(
        backgroundColor: feedSurface(context),
        appBar: sectionBar(context, t.editProfile, actions: [
          if (_loaded)
            IconButton(
                tooltip: t.profilePreview,
                icon: const Icon(Icons.visibility_outlined),
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      useSafeArea: true,
                      isScrollControlled: true,
                      backgroundColor: feedSurface(context),
                      builder: (ctx) => SafeArea(
                          child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(children: [
                                      Expanded(
                                          child: Text(t.profilePreview,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 19))),
                                      CloseButton(
                                          onPressed: () => Navigator.pop(ctx))
                                    ]),
                                    NeighbourCard(
                                        name: _name.text,
                                        city: _place?.city ?? '',
                                        bio: _bio.text,
                                        languages: _languages,
                                        skills: _skills,
                                        demo: DemoStore.instance.demoMode,
                                        verified:
                                            !DemoStore.instance.demoMode &&
                                                (currentFirebaseUser()
                                                        ?.emailVerified ??
                                                    false))
                                  ]))));
                })
        ]),
        bottomNavigationBar: !_loaded
            ? null
            : SafeArea(
                child: Padding(
                    padding: sectionInsets(context, bottom: 12),
                    child: FilledButton.icon(
                        onPressed: _busy ? null : _save,
                        icon: _busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.check_rounded),
                        label: Text(t.commonSave),
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50))))),
        body: _failed
            ? Center(
                child: TextButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: Text(t.commonRetry),
                    onPressed: () {
                      setState(() => _failed = false);
                      _load();
                    }))
            : !_loaded
                ? const Center(child: CircularProgressIndicator())
                : AbsorbPointer(
                    absorbing: _busy,
                    child: SingleChildScrollView(
                        padding: sectionInsets(context),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SectionIntro(
                                  t.profileIntro, t.profilePrivacy, 'social'),
                              const SizedBox(height: 20),
                              TextField(
                                controller: _name,
                                decoration: InputDecoration(
                                  labelText:
                                      AppLocalizations.of(context)!.fullName,
                                  prefixIcon:
                                      Icon(Icons.person_outline_rounded),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                // Real mode: the account email is the identity;
                                // editing a copy here only made surfaces diverge.
                                readOnly: !DemoStore.instance.demoMode,
                                decoration: InputDecoration(
                                  labelText:
                                      AppLocalizations.of(context)!.email,
                                  prefixIcon:
                                      Icon(Icons.alternate_email_rounded),
                                  helperText: DemoStore.instance.demoMode
                                      ? null
                                      : AppLocalizations.of(context)!
                                          .signUpNote,
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _bio,
                                maxLength: 240,
                                maxLines: 3,
                                decoration: InputDecoration(
                                  labelText:
                                      AppLocalizations.of(context)!.bioLabel,
                                  hintText:
                                      AppLocalizations.of(context)!.bioHint,
                                  prefixIcon: Icon(Icons.notes_rounded),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                AppLocalizations.of(context)!.languagesLabel,
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final lang in const [
                                    ('en', 'English'),
                                    ('tr', 'Türkçe'),
                                    ('nl', 'Nederlands'),
                                    ('de', 'Deutsch'),
                                  ])
                                    FilterChip(
                                      label: Text(lang.$2),
                                      selected: _languages.contains(lang.$1),
                                      onSelected: (v) => setState(() {
                                        if (v) {
                                          _languages.add(lang.$1);
                                        } else {
                                          _languages.remove(lang.$1);
                                        }
                                      }),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Text(
                                AppLocalizations.of(context)!.location,
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              if (_loaded)
                                PlacePicker(
                                  key: ValueKey(_place?.id ?? 'none'),
                                  initialPlace: _place,
                                  onChanged: (p) => setState(() => _place = p),
                                ),
                              const SizedBox(height: 16),
                              Text(
                                AppLocalizations.of(context)!.skillsLabel,
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                AppLocalizations.of(context)!.skillsHint,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context).hintColor),
                              ),
                              const SizedBox(height: 6),
                              Wrap(spacing: 6, children: [
                                for (final s in _skills)
                                  InputChip(
                                      label: Text(localizedSkill(context, s)),
                                      onDeleted: () =>
                                          setState(() => _skills.remove(s)))
                              ]),
                              const SizedBox(height: 10),
                              TextField(
                                  controller: _query,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                      labelText: t.skillSearch,
                                      prefixIcon:
                                          const Icon(Icons.search_rounded),
                                      suffixIcon: query.isEmpty
                                          ? null
                                          : IconButton(
                                              icon: const Icon(Icons.clear),
                                              onPressed: () =>
                                                  setState(_query.clear)),
                                      counterText: '${_skills.length} / 12')),
                              if (matches.values.every((v) => v.isEmpty))
                                Text(t.profileNoMatch),
                              for (final cat in kCategoryCodes)
                                if (matches[cat]!.isNotEmpty)
                                  ExpansionTile(
                                      key: ValueKey((cat, query.isNotEmpty)),
                                      initiallyExpanded: query.isNotEmpty,
                                      tilePadding: EdgeInsets.zero,
                                      leading: CategoryArt(cat, size: 46),
                                      title: Text(
                                          localizedCategory(context, cat),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700)),
                                      children: [
                                        Align(
                                            alignment: Alignment.centerLeft,
                                            child: Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                children: [
                                                  for (final s in matches[cat]!)
                                                    FilterChip(
                                                        label: Text(
                                                            localizedSkill(
                                                                context, s)),
                                                        selected:
                                                            _skills.contains(s),
                                                        onSelected: _skills
                                                                        .length >=
                                                                    12 &&
                                                                !_skills
                                                                    .contains(s)
                                                            ? null
                                                            : (v) =>
                                                                setState(() {
                                                                  if (v) {
                                                                    _skills
                                                                        .add(s);
                                                                  } else {
                                                                    _skills
                                                                        .remove(
                                                                            s);
                                                                  }
                                                                }))
                                                ])),
                                        const SizedBox(height: 10)
                                      ])
                            ]))));
  }
}
