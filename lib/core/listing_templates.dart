import '../l10n/app_localizations.dart';

/// A ready-made starting point for a new listing. Tapping one in
/// the template picker prefills the form (kind, category,
/// subcategory, title, description, capacity, duration); the user
/// edits everything before publishing, so a template is never
/// posted as-is without review. Title/description are localized
/// (tpl_<id>_title / tpl_<id>_desc in the ARB files); the rest are
/// stable codes from taxonomy.dart.
class ListingTemplate {
  final String id;
  final String kind; // request | offer
  final String category;
  final String subcategory;
  final int capacity;
  final bool groupActivity;
  final int validDays;
  final bool repeatWeekly;

  const ListingTemplate({
    required this.id,
    required this.kind,
    required this.category,
    this.subcategory = '',
    this.capacity = 1,
    this.groupActivity = false,
    required this.validDays,
    this.repeatWeekly = false,
  });

  String title(AppLocalizations l10n) => switch (id) {
        'cycle_ask' => l10n.tplCycleAskTitle,
        'coffee_meet' => l10n.tplCoffeeTitle,
        'dutch_practice' => l10n.tplDutchTitle,
        'groceries_request' => l10n.tplGroceriesRequestTitle,
        'ladder_borrow' => l10n.tplLadderBorrowTitle,
        'tools_offer' => l10n.tplToolsOfferTitle,
        'language_help' => l10n.tplLanguageHelpTitle,
        'language_practice' => l10n.tplLanguagePracticeTitle,
        'moving_help' => l10n.tplMovingHelpTitle,
        'soup_sharing' => l10n.tplSoupSharingTitle,
        'walking_group' => l10n.tplWalkingGroupTitle,
        'bike_repair' => l10n.tplBikeRepairTitle,
        'childcare_swap' => l10n.tplChildcareSwapTitle,
        _ => id,
      };

  String description(AppLocalizations l10n) => switch (id) {
        'cycle_ask' => l10n.tplCycleAskDesc,
        'coffee_meet' => l10n.tplCoffeeDesc,
        'dutch_practice' => l10n.tplDutchDesc,
        'groceries_request' => l10n.tplGroceriesRequestDesc,
        'ladder_borrow' => l10n.tplLadderBorrowDesc,
        'tools_offer' => l10n.tplToolsOfferDesc,
        'language_help' => l10n.tplLanguageHelpDesc,
        'language_practice' => l10n.tplLanguagePracticeDesc,
        'moving_help' => l10n.tplMovingHelpDesc,
        'soup_sharing' => l10n.tplSoupSharingDesc,
        'walking_group' => l10n.tplWalkingGroupDesc,
        'bike_repair' => l10n.tplBikeRepairDesc,
        'childcare_swap' => l10n.tplChildcareSwapDesc,
        _ => '',
      };
}

/// Common neighbourhood requests/offers, requests first so the
/// picker opens with the most common ask. Durations must stay in
/// validDayOptionsFor(kind) (constants.dart).
const List<ListingTemplate> kListingTemplates = [
  ListingTemplate(
    id: 'groceries_request',
    kind: 'request',
    category: 'food',
    subcategory: 'grocery_shopping',
    validDays: 7,
  ),
  ListingTemplate(
    id: 'ladder_borrow',
    kind: 'request',
    category: 'home_repair',
    subcategory: 'small_repairs',
    validDays: 7,
  ),
  ListingTemplate(
    id: 'moving_help',
    kind: 'request',
    category: 'cleaning',
    subcategory: 'moving_help',
    capacity: 2,
    validDays: 7,
  ),
  ListingTemplate(
    id: 'language_practice',
    kind: 'request',
    category: 'education',
    subcategory: 'conversation_practice',
    validDays: 14,
  ),
  ListingTemplate(
    id: 'soup_sharing',
    kind: 'offer',
    category: 'food',
    subcategory: 'home_cooking',
    capacity: 10,
    validDays: 7,
    repeatWeekly: true,
  ),
  ListingTemplate(
    id: 'walking_group',
    kind: 'offer',
    category: 'social',
    subcategory: 'walking_buddy',
    capacity: 8,
    groupActivity: true,
    validDays: 30,
    repeatWeekly: true,
  ),
  ListingTemplate(
    id: 'bike_repair',
    kind: 'offer',
    category: 'vehicle',
    subcategory: 'bike_repair',
    validDays: 30,
  ),
  ListingTemplate(
    id: 'tools_offer',
    kind: 'offer',
    category: 'home_repair',
    subcategory: 'small_repairs',
    validDays: 30,
  ),
  ListingTemplate(
    id: 'language_help',
    kind: 'offer',
    category: 'education',
    subcategory: 'conversation_practice',
    capacity: 3,
    validDays: 30,
  ),
  ListingTemplate(
    id: 'childcare_swap',
    kind: 'offer',
    category: 'care',
    subcategory: 'childcare',
    capacity: 2,
    validDays: 30,
  ),
  ListingTemplate(
      id: 'cycle_ask',
      kind: 'request',
      category: 'vehicle',
      subcategory: 'bike_repair',
      validDays: 7),
  ListingTemplate(
      id: 'coffee_meet',
      kind: 'offer',
      category: 'social',
      subcategory: 'chat_companion',
      capacity: 6,
      groupActivity: true,
      validDays: 30),
  ListingTemplate(
      id: 'dutch_practice',
      kind: 'request',
      category: 'education',
      subcategory: 'dutch',
      validDays: 14),
];
