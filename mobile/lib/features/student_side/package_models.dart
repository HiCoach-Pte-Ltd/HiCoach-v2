import '../../core/models/json_fields.dart';
import 'booking_models.dart' show PromoRow;
import 'card_models.dart' show helpLink;
import 'student_models.dart' show LessonFact;

/// "Your packages" (`GET /api/v1/student/packages`): the login's credit and
/// packages with each coach, in hicoach.app's words.
class StudentPackages {
  StudentPackages.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      coaches = jsonList(j, 'coaches', PackageCoach.fromJson),
      noneLine = jsonOptString(j, 'none_line'),
      next = jsonList(
        j,
        'next',
        (n) =>
            (label: jsonString(n, 'label'), address: jsonString(n, 'address')),
      );

  final String title;
  final List<PackageCoach> coaches;

  /// "No packages or credit yet", only with no coach listed.
  final String? noneLine;

  /// With [noneLine], the way on: "Packages with Daniel Reyes", "Book a lesson
  /// with Daniel" or "Find a coach", each with the app's screen it opens.
  final List<({String label, String address})> next;
}

class PackageCoach {
  PackageCoach.fromJson(Map<String, dynamic> j)
    : name = jsonString(j, 'name'),
      photoUrl = jsonOptString(j, 'photo_url'),
      creditLines = jsonStrings(j, 'credit_lines'),
      packages = jsonList(j, 'packages', PackageEntry.fromJson);

  final String name;
  final String? photoUrl;

  /// "10 h of tennis credit, expires 11 Dec 2027", one for each sport.
  final List<String> creditLines;
  final List<PackageEntry> packages;
}

/// A package whose auto-renew can be switched.
class PackageEntry {
  PackageEntry.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      line = jsonString(j, 'line'),
      button = jsonString(j, 'button'),
      autoRenew = jsonBool(j, 'auto_renew'),
      renewNowLine = jsonOptString(j, 'renew_now_line'),
      shownCents = j.containsKey('shown_cents')
          ? jsonOptInt(j, 'shown_cents')
          : null,
      shown = j['shown'] as String?,
      apiPath = jsonOptString(j, 'api_path'),
      webUrl = jsonOptString(j, 'web_url');

  final String id;

  /// "Your 10 hours of tennis renews automatically."
  final String line;

  /// "Turn off", "Turn on", "Turn on and pay S$955" or "Add a card to turn it
  /// on".
  final String button;
  final bool autoRenew;

  /// "Turning this on buys the next package now: S$955 from your card.",
  /// when turning it on charges the card at once; it is asked first.
  final String? renewNowLine;

  /// The price [renewNowLine] and [button] name, sent back with the tap: the
  /// API buys nothing once it isn't the price.
  final int? shownCents;

  /// What the packages bought right after that one take, sent back as it came.
  final String? shown;

  /// Posted to switch it; null while a card is needed first.
  final String? apiPath;

  /// hicoach.app's card page when a card is needed; null while payments are
  /// off there.
  final String? webUrl;
}

/// A package the coach sent (`GET /api/v1/student/package_links/:code`), as
/// hicoach.app/p/CODE reads it: open, bought or closed. Only an open link has
/// [terms] and [buy]; only a bought one has [bookButton].
class PackageLinkPage {
  PackageLinkPage.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      intro = jsonOptString(j, 'intro'),
      coachName = jsonString(jsonMap(j, 'coach'), 'name'),
      coachSlug = jsonString(jsonMap(j, 'coach'), 'slug'),
      coachPhotoUrl = jsonOptString(jsonMap(j, 'coach'), 'photo_url'),
      // A package's rows have no place to open in Maps.
      rows = jsonList(
        j,
        'rows',
        (r) => LessonFact.fromJson({'maps_url': null, ...r}),
      ),
      terms = jsonOptString(j, 'terms'),
      deal = switch (jsonOptMap(j, 'deal')) {
        final d? => PackageDeal.fromJson(d),
        null => null,
      },
      buy = switch (jsonOptMap(j, 'buy')) {
        final b? => PackageBuy.fromJson(b),
        null => null,
      },
      bookButton = jsonOptString(j, 'book_button');

  /// "10 hours of tennis with Daniel Reyes", or how it stands ("Your package
  /// is bought").
  final String title;
  final String? intro;
  final String coachName;

  /// The coach's address, which opens their booking screen ([bookButton]).
  final String coachSlug;
  final String? coachPhotoUrl;

  /// Package, Price, Use it by; none once closed. A [deal] takes the Price
  /// row's place.
  final List<LessonFact> rows;
  final String? terms;

  /// A package priced as a discount off the coach's rate, while it can be
  /// bought; null otherwise.
  final PackageDeal? deal;
  final PackageBuy? buy;

  /// "Book a lesson with Daniel", once bought.
  final String? bookButton;
}

/// A coach's packages on offer (`GET /api/v1/student/coaches/:slug/packages`),
/// as hicoach.app/daniel-reyes/packages reads them, from the booking screen's
/// "Buy a package". Only the way in: a package picked is bought on the
/// package link's screen.
class CoachPackages {
  CoachPackages.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      line = jsonString(j, 'line'),
      coachName = jsonString(jsonMap(j, 'coach'), 'name'),
      coachPhotoUrl = jsonOptString(jsonMap(j, 'coach'), 'photo_url'),
      offers = jsonList(j, 'packages', PackageOffer.fromJson),
      bookButton = jsonOptString(j, 'book_button'),
      help = helpLink(j);

  /// "Buy a package".
  final String title;

  /// Above the packages ("Choose a package to see it in full. ..."), or in
  /// their place when there is none to pick: nothing on offer, or a login
  /// HiCoach stopped from booking.
  final String line;
  final String coachName;
  final String? coachPhotoUrl;

  /// By sport, then the fewest hours first; empty with nothing to pick.
  final List<PackageOffer> offers;

  /// "Book a lesson with Daniel", only with nothing on offer.
  final String? bookButton;

  /// "Message HiCoach", its WhatsApp chat: only for a login HiCoach stopped
  /// from booking.
  final ({String label, String url})? help;
}

/// One package on offer, with its button.
class PackageOffer {
  PackageOffer.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      title = jsonString(j, 'title'),
      // A package's rows have no place to open in Maps.
      rows = jsonList(
        j,
        'rows',
        (r) => LessonFact.fromJson({'maps_url': null, ...r}),
      ),
      deal = switch (jsonOptMap(j, 'deal')) {
        final d? => PackageDeal.fromJson(d),
        null => null,
      },
      button = jsonString(j, 'button'),
      apiPath = jsonString(j, 'api_path');

  final String id;

  /// "10 hours of tennis".
  final String title;

  /// Price and Use it by. A [deal] takes the Price row's place.
  final List<LessonFact> rows;
  final PackageDeal? deal;

  /// "See package".
  final String button;

  /// POSTed to pick it: answers the code of the link to buy it through.
  final String apiPath;
}

/// A package priced as a discount off the coach's hourly rate (Joshua, 20
/// Dec 2026), in the API's words: the rate's price to cross out, the price,
/// the label and the saving.
class PackageDeal {
  PackageDeal.fromJson(Map<String, dynamic> j)
    : was = jsonString(j, 'was'),
      now = jsonString(j, 'now'),
      badge = jsonString(j, 'badge'),
      anHour = jsonString(j, 'an_hour'),
      line = jsonString(j, 'line');

  /// "S$1,000", shown crossed out.
  final String was;

  /// "S$900".
  final String now;

  /// "10% off".
  final String badge;

  /// "S$90 an hour".
  final String anHour;

  /// "You save S$100 on Daniel's S$100 hourly rate."
  final String line;
}

/// Buying an open link: the "Renew automatically" box, what paying does and
/// the button, or in [blocked] what stops this login buying for now.
class PackageBuy {
  PackageBuy.fromJson(Map<String, dynamic> j)
    : apiPath = jsonOptString(j, 'api_path'),
      blocked = switch (jsonOptMap(j, 'blocked')) {
        final b? => (
          line: jsonString(b, 'line'),
          button: jsonOptString(b, 'button'),
          webUrl: jsonOptString(b, 'web_url'),
        ),
        null => null,
      },
      autoRenewLabel = jsonString(jsonMap(j, 'auto_renew'), 'label'),
      autoRenewHint = jsonString(jsonMap(j, 'auto_renew'), 'hint'),
      autoRenewChecked = jsonBool(jsonMap(j, 'auto_renew'), 'checked'),
      autoRenewOffered =
          jsonMap(j, 'auto_renew')['offered'] == null ||
          jsonBool(jsonMap(j, 'auto_renew'), 'offered'),
      promo = switch (jsonOptMap(j, 'promo')) {
        final p? => (
          row: PromoRow.fromJson(p),
          line: jsonOptString(p, 'line'),
          refusal: jsonOptString(p, 'refusal'),
        ),
        null => null,
      },
      paymentLine = jsonOptString(j, 'payment_line'),
      payingWith = jsonOptString(j, 'paying_with'),
      cardUrl = jsonOptString(j, 'card_url'),
      shownCents = j.containsKey('shown_cents')
          ? jsonInt(j, 'shown_cents')
          : null,
      shown = j['shown'] as String?,
      shownCard = j['shown_card'] as String?,
      had = (minutes: null, latest: jsonOptString(j, 'latest_purchase')),
      button = jsonString(j, 'button');

  /// POSTed to buy; null while [blocked].
  final String? apiPath;

  /// The price [button] and the lines here were written with, in cents. It
  /// is never shown or worked with: it goes back to the API with Pay as it
  /// came, and the API refuses a press whose price has changed since. Null
  /// from a server from before it was sent, which compares nothing.
  final int? shownCents;

  /// The same for how long the credit lasts, as "Use it by" says it.
  final String? shown;

  /// The same for the card [payingWith] names.
  final String? shownCard;
  final PackageHad had;

  /// "Add a card before you buy." with "Add a card to buy" and hicoach.app's
  /// card page; a login HiCoach stopped from booking has no button.
  final ({String line, String? button, String? webUrl})? blocked;
  final String autoRenewLabel;
  final String autoRenewHint;
  final bool autoRenewChecked;

  /// Whether the box is shown: not while HiCoach has automatic renewal off.
  /// True from a server from before it was sent.
  final bool autoRenewOffered;

  /// The "Promo code" row, while the coach has a code for packages running
  /// or one was typed; null otherwise and while [blocked]. With a code
  /// typed, `line` says what it takes off ("This package is S$915 (S$40 off
  /// with SUMMER).") or `refusal` why it can't be used here.
  final ({PromoRow row, String? line, String? refusal})? promo;

  /// "S$955 is taken from your card now.", or "Nothing is taken from your
  /// card." when a code takes the whole price.
  final String? paymentLine;

  /// "Paying with Visa ending 4242", with [cardUrl] for "Change"; null when
  /// nothing is taken.
  final String? payingWith;
  final String? cardUrl;

  /// "Pay S$955", or "Get this package" when nothing is taken.
  final String button;
}

/// What the page said when Pay was pressed, sent back with it:
/// [PackageBuy.shownCents], [PackageBuy.shown] and [PackageBuy.shownCard].
typedef PackageShown = ({int? cents, String? credit, String? card});

/// Sent back with Pay as the API gave it, and never shown: [minutes] with a
/// yes to [PackageAnother], and which purchase of the package was their
/// newest as the page, or the question, was written ([latest]).
typedef PackageHad = ({int? minutes, String? latest});

/// Asked before another of a package they still have credit of is paid for
/// (`another` in Pay's refusal, `package_have_some`).
class PackageAnother {
  PackageAnother.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      line = jsonString(j, 'line'),
      button = jsonString(j, 'button'),
      notNowLabel = jsonString(j, 'not_now_label'),
      had = (
        minutes: jsonInt(j, 'have_minutes'),
        latest: jsonString(j, 'latest_purchase'),
      );

  /// "Buy another?", and "You still have 7 h of this package. It expires on
  /// 11 Dec 2027. Nothing has been taken."
  final String title;
  final String line;

  /// "Buy another for S$955", and "Not now".
  final String button;
  final String notNowLabel;

  /// Goes back to the API with the yes: with more left by then, or bought
  /// again since, it asks again.
  final PackageHad had;
}

/// The bank's approval of a package payment, when it asked for one (`approve`
/// in Pay's refusal), in hicoach.app's words.
class PackageApproval {
  PackageApproval.fromJson(Map<String, dynamic> j)
    : line = jsonString(j, 'line'),
      button = jsonString(j, 'button'),
      openingLabel = jsonString(j, 'opening_label'),
      failedLine = jsonString(j, 'failed_line'),
      factsLine = jsonString(j, 'facts_line'),
      notNowLabel = jsonString(j, 'not_now_label'),
      setupPath = jsonString(j, 'setup_path'),
      payPath = jsonString(j, 'pay_path');

  /// "Your bank wants you to approve this payment. S$955 is taken from
  /// your card once you have."
  final String line;

  /// "Approve with your bank", then [openingLabel] while Airwallex's screen
  /// opens.
  final String button;
  final String openingLabel;

  /// Said when Airwallex's screen fails without a sentence of its own.
  final String failedLine;

  /// Where the card's details go, and Singapore cards only.
  final String factsLine;

  /// "Not now", which goes back to Pay.
  final String notNowLabel;

  /// POSTed for what Airwallex's screen needs, then once it has finished.
  final String setupPath;
  final String payPath;
}
