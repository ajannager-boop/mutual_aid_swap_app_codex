import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'demo/demo_store.dart';
import '../l10n/app_localizations.dart';
import 'event_time.dart';
import 'models/request_model.dart';

extension DemoPresentation on RequestModel {
  DemoCopy? sampleCopy(BuildContext context) =>
      kIsWeb && DemoStore.instance.demoMode
          ? demoListingCopy(this, AppLocalizations.of(context)!)
          : null;

  String displayTitle(BuildContext context) =>
      sampleCopy(context)?.title ?? title;
}

/// Localize only untouched examples. A demo user can edit their own listings.
typedef DemoCopy = ({String title, String body, String reward});

DemoCopy? demoListingCopy(RequestModel r, AppLocalizations t) {
  switch (r.id) {
    case 'demo-ride':
    case 'demo-games':
      final ride = r.id == 'demo-ride';
      final start = eventStart(r.description);
      if (start == null ||
          r.title !=
              (ride
                  ? 'A bike ride in the city park'
                  : 'Board games in Strijp') ||
          eventBody(r.description) !=
              (ride
                  ? 'Meet at the entrance to Stadswandelpark for an easy half-hour ride.'
                  : 'Let’s start with a few short games. I’ll bring them. We can play in English and Dutch.')) {
        return null;
      }
      return (
        title: ride ? t.demoRideTitle : t.demoGamesTitle,
        body: eventStamp(start) + (ride ? t.demoRideBody : t.demoGamesBody),
        reward: r.rewardNote
      );
    case 'demo-arrival-coffee':
      if (r.title != 'Dutch over coffee' ||
          r.description !=
              'Let’s practise Dutch for half an hour at a café in Strijp on Tuesday evening. Beginners welcome.') {
        return null;
      }
      return (
        title: t.demoCoffeeTitle,
        body: t.demoCoffeeBody,
        reward: r.rewardNote
      );
    case 'demo-arrival-tools':
      if (r.title != 'Borrow tools for your furniture' ||
          r.description !=
              'Putting together a desk or a bookcase? Borrow my Allen keys and screwdrivers for the weekend.') {
        return null;
      }
      return (
        title: t.demoToolsTitle,
        body: t.demoToolsBody,
        reward: r.rewardNote
      );
    case 'demo-own':
      if (r.title != 'Looking for a ladder this weekend' ||
          r.description !=
              'Need a stable ladder for two hours to clean the gutters. Happy to return the favour with a home-cooked meal.') {
        return null;
      }
      return (
        title: t.demoLadderTitle,
        body: t.demoLadderBody,
        reward: r.rewardNote == 'Home-cooked meal'
            ? t.demoLadderReward
            : r.rewardNote
      );
    case 'demo-group':
      if (r.title != 'Sunday walking group in Genneper Parken' ||
          r.description !=
              'Easy 5 km walk, coffee afterwards. Everyone welcome, dogs too. We meet at the main entrance.') {
        return null;
      }
      return (
        title: t.demoWalkTitle,
        body: t.demoWalkBody,
        reward: r.rewardNote
      );
    case 'demo-group-done':
      if (r.title != 'Neighbourhood cleanup at the canal' ||
          r.description !=
              'We cleaned the canal banks together. Thanks everyone who joined!') {
        return null;
      }
      return (
        title: t.demoCanalTitle,
        body: t.demoCanalBody,
        reward: r.rewardNote
      );
    case 'demo-done-1to1':
      if (r.title != 'Help hanging a shelf' ||
          r.description != 'Two shelves in the hallway, drill needed.') {
        return null;
      }
      return (
        title: t.demoShelfTitle,
        body: t.demoShelfBody,
        reward: r.rewardNote
      );
    case 'demo-own-group':
      if (r.title != 'Soup distribution at the community centre' ||
          r.description !=
              'We serve soup for neighbours on Saturday. Helpers welcome for serving and washing up.') {
        return null;
      }
      return (
        title: t.demoServeTitle,
        body: t.demoServeBody,
        reward: r.rewardNote
      );
    case 'demo-1':
      if (r.title != 'Help carrying a sofa upstairs' ||
          r.description !=
              'Moving a two-seat sofa to the second floor on Saturday morning. Coffee and lunch are on me.') {
        return null;
      }
      return (
        title: t.demoSofaTitle,
        body: t.demoSofaBody,
        reward: r.rewardNote == 'Lunch + homemade cake'
            ? t.demoSofaReward
            : r.rewardNote
      );
    case 'demo-2':
      if (r.title != 'Bisiklet tamiri yapabilirim' ||
          r.description !=
              'Lastik, fren ve vites ayarı yapıyorum. Parçayı sen getir, işçilik benden. Hafta sonları müsaitim.') {
        return null;
      }
      return (
        title: t.demoBikeTitle,
        body: t.demoBikeBody,
        reward: r.rewardNote == 'Bir kahve yeterli'
            ? t.demoBikeReward
            : r.rewardNote
      );
    case 'demo-3':
      if (r.title != 'Boodschappen voor mijn moeder' ||
          r.description !=
              'Mijn moeder (78) heeft hulp nodig met de wekelijkse boodschappen op donderdagmiddag.') {
        return null;
      }
      return (
        title: t.demoGroceryTitle,
        body: t.demoGroceryBody,
        reward: r.rewardNote == 'Reiskosten worden vergoed'
            ? t.demoGroceryReward
            : r.rewardNote
      );
    case 'demo-4':
      if (r.title != 'Ev yemekleri paylaşıyorum' ||
          r.description !=
              'Her cuma fazla pişiriyorum; bir porsiyon sıcak yemek isteyen komşulara ücretsiz verebilirim.') {
        return null;
      }
      return (
        title: t.demoMealTitle,
        body: t.demoMealBody,
        reward: r.rewardNote
      );
    case 'demo-5':
      if (r.title != 'Dutch conversation practice' ||
          r.description !=
              'I am learning Dutch (A2) and looking for a conversation partner for one hour a week. I can teach German in return.') {
        return null;
      }
      return (
        title: t.demoPracticeTitle,
        body: t.demoPracticeBody,
        reward: r.rewardNote == 'German lessons in return'
            ? t.demoPracticeReward
            : r.rewardNote
      );
    case 'demo-6':
      if (r.title != 'Çocuklara matematik dersi' ||
          r.description !=
              'İlkokul ve ortaokul öğrencilerine hafta içi akşamları matematik ve Türkçe desteği verebilirim.') {
        return null;
      }
      return (
        title: t.demoTutorTitle,
        body: t.demoTutorBody,
        reward: r.rewardNote
      );
    case 'demo-7':
      if (r.title != 'Sıcak çorba ihtiyacım var' ||
          r.description !=
              'Akşam yemeği için sıcak çorba yapabilecek biri arıyorum. Hastayım, dışarı çıkamıyorum.') {
        return null;
      }
      return (
        title: t.demoSoupTitle,
        body: t.demoSoupBody,
        reward: r.rewardNote == 'Karşılığında ev yapımı kurabiye'
            ? t.demoSoupReward
            : r.rewardNote
      );
    case 'demo-8':
      if (r.title != 'Hilfe beim Streichen angeboten' ||
          r.description !=
              'Ich streiche gerne und habe am Wochenende Zeit für ein Zimmer. Farbe und Material bitte bereitstellen.') {
        return null;
      }
      return (
        title: t.demoPaintTitle,
        body: t.demoPaintBody,
        reward: r.rewardNote == 'Ein gemeinsames Abendessen'
            ? t.demoPaintReward
            : r.rewardNote
      );
    default:
      return null;
  }
}
