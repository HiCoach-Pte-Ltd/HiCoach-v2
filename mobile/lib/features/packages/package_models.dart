import '../../core/models/get_checked.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/price_advice.dart';
import '../links/link_models.dart' show LinkShare;

/// The packages the coach offers (`GET /api/v1/coach/packages`): hours of
/// one sport for one price. The API words every line; the app shows them.
class CoachPackages {
  const CoachPackages({
    required this.packages,
    required this.links,
    required this.sports,
    required this.hoursChoices,
    required this.expiryWeeks,
    required this.upfrontAllowed,
    required this.upfrontLine,
    this.getChecked,
    this.renewalsOn = true,
  });

  final List<CoachPackage> packages;

  /// The package links sent: those not bought yet first, then the latest
  /// that were bought.
  final List<PackageLinkSent> links;

  /// The sports the coach teaches, to pick a new package's sport from.
  final List<PackageSport> sports;

  /// The sizes offered first, in hours: 5, 10 and 20.
  final List<int> hoursChoices;

  /// How many weeks credit lasts unless the coach says otherwise: 52.
  final int expiryWeeks;

  /// Whether this coach can choose "Paid upfront".
  final bool upfrontAllowed;

  /// Why not, when they can't.
  final String? upfrontLine;

  /// The way to open it by being checked; null when it is open.
  final GetChecked? getChecked;

  /// Whether packages can renew by themselves: false while HiCoach's staff
  /// have that off. True when the server is from before it was sent.
  final bool renewalsOn;

  CoachPackage? find(String id) =>
      packages.where((p) => p.id == id).firstOrNull;

  factory CoachPackages.fromJson(Map<String, dynamic> json) => CoachPackages(
    packages: jsonList(json, 'packages', CoachPackage.fromJson),
    links: jsonList(json, 'links', PackageLinkSent.fromJson),
    sports: jsonList(json, 'sports', PackageSport.fromJson),
    hoursChoices: _ints(json, 'hours_choices'),
    expiryWeeks: jsonInt(json, 'expiry_weeks'),
    renewalsOn: json['renewals_on'] != false,
    upfrontAllowed: jsonBool(json, 'upfront_allowed'),
    upfrontLine: jsonOptString(json, 'upfront_line'),
    getChecked: GetChecked.maybe(json),
  );
}

List<int> _ints(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is! List || v.any((e) => e is! int)) {
    throw FormatException('"$key" must be a list of whole numbers, got $v');
  }
  return v.cast<int>();
}

/// A package link the coach sent (spec, "Payment links").
class PackageLinkSent {
  const PackageLinkSent({
    required this.id,
    required this.packageId,
    required this.title,
    required this.student,
    required this.status,
    required this.line,
    required this.share,
  });

  final String id;
  final String packageId;

  /// "10 hours of tennis".
  final String title;

  /// Who it was sent to ("Lisa Moh, for Chloe", or "Marcus Tan" for a student
  /// with their own login), or "New student".
  final String student;

  /// `waiting` (can be bought), `paused` (closed while its package is
  /// paused or can't be bought at its price) or `bought`.
  final String status;

  /// "Sent Sat 12 Dec · not bought yet".
  final String line;

  /// How to share it again; null once it is bought.
  final LinkShare? share;

  bool get bought => status == 'bought';

  factory PackageLinkSent.fromJson(Map<String, dynamic> j) {
    final share = jsonOptMap(j, 'share');
    return PackageLinkSent(
      id: jsonString(j, 'id'),
      packageId: jsonString(j, 'package_id'),
      title: jsonString(j, 'title'),
      student: jsonString(j, 'student'),
      status: jsonString(j, 'status'),
      line: jsonString(j, 'line'),
      share: share == null ? null : LinkShare.fromJson(share),
    );
  }
}

class CoachPackage {
  const CoachPackage({
    required this.id,
    required this.sportId,
    required this.sport,
    required this.hours,
    required this.priceCents,
    required this.discountPercent,
    required this.discountLine,
    required this.expiryWeeks,
    required this.payout,
    required this.status,
    required this.title,
    required this.priceLine,
    required this.termsLine,
    required this.receiveLine,
  });

  final String id;
  final String sportId;
  final String sport;
  final int hours;
  final int priceCents;

  /// The percentage off the hourly rate times the hours that sets the
  /// price; null for a typed price.
  final int? discountPercent;

  /// "10% off S$1,000 (10 hours at your S$100 rate). …"; null without a
  /// discount.
  final String? discountLine;
  final int expiryWeeks;

  /// `per_lesson` or `upfront`.
  final String payout;

  /// `active` or `paused`.
  final String status;

  /// "10 hours of tennis".
  final String title;

  /// "S$750 · S$75 an hour, S$5 less than your rate".
  final String priceLine;

  /// "Credit lasts 52 weeks · Paid per lesson".
  final String termsLine;

  /// "You receive S$717.50 after the S$32.50 fee (3.6% + S$0.50 + S$0.50 an
  /// hour): …".
  final String receiveLine;

  bool get paused => status == 'paused';
  bool get upfront => payout == payoutUpfront;

  factory CoachPackage.fromJson(Map<String, dynamic> json) => CoachPackage(
    id: jsonString(json, 'id'),
    sportId: jsonString(json, 'sport_id'),
    sport: jsonString(json, 'sport'),
    hours: jsonInt(json, 'hours'),
    priceCents: jsonInt(json, 'price_cents'),
    discountPercent: jsonOptInt(json, 'discount_percent'),
    discountLine: jsonOptString(json, 'discount_line'),
    expiryWeeks: jsonInt(json, 'expiry_weeks'),
    payout: jsonString(json, 'payout'),
    status: jsonString(json, 'status'),
    title: jsonString(json, 'title'),
    priceLine: jsonString(json, 'price_line'),
    termsLine: jsonString(json, 'terms_line'),
    receiveLine: jsonString(json, 'receive_line'),
  );
}

/// One of the coach's sports, as a package's sport.
class PackageSport {
  const PackageSport({
    required this.sportId,
    required this.name,
    required this.hourlyRateCents,
  });

  final String sportId;
  final String name;

  /// Null while the sport waits for its rate.
  final int? hourlyRateCents;

  factory PackageSport.fromJson(Map<String, dynamic> json) => PackageSport(
    sportId: jsonString(json, 'sport_id'),
    name: jsonString(json, 'name'),
    hourlyRateCents: jsonOptInt(json, 'hourly_rate_cents'),
  );
}

/// What a package would say before it is saved (`GET
/// /api/v1/coach/packages/preview`).
class PackagePreview {
  const PackagePreview({
    required this.title,
    required this.priceCents,
    required this.discountLine,
    required this.priceLine,
    required this.termsLine,
    required this.receiveLine,
    required this.suggestion,
    this.shown,
  });

  final String title;

  /// The price: the one typed, or the one a discount works out.
  final int priceCents;

  /// What a discount is off; null for a typed price.
  final String? discountLine;
  final String priceLine;
  final String termsLine;
  final String receiveLine;

  /// The package price to charge to receive the price typed; null when
  /// that would pass the most the package can cost.
  final PriceSuggestion? suggestion;

  /// The price, to send back with the package ([shownChanged]). Null from an
  /// older server.
  final String? shown;

  factory PackagePreview.fromJson(Map<String, dynamic> json) => PackagePreview(
    title: jsonString(json, 'title'),
    priceCents: jsonInt(json, 'price_cents'),
    discountLine: jsonOptString(json, 'discount_line'),
    priceLine: jsonString(json, 'price_line'),
    termsLine: jsonString(json, 'terms_line'),
    receiveLine: jsonString(json, 'receive_line'),
    suggestion: PriceSuggestion.fromJson(json),
    shown: json['shown'] as String?,
  );
}

const payoutPerLesson = 'per_lesson';
const payoutUpfront = 'upfront';

const minPackageHours = 2;
const maxPackageHours = 100;
const minPackageWeeks = 4;
const maxPackageWeeks = 104;

/// The most a package can cost for each of its hours, S$1,000. The least is
/// the package's own fee, which only the API works out: it refuses a lower
/// price in its own words.
const maxPackageCentsAnHour = 100000;

int? _whole(String text, int min, int max) {
  final n = int.tryParse(text.trim());
  return n != null && n >= min && n <= max ? n : null;
}

/// The discount the coach typed, in whole percent: 1 to 99, or null.
int? parsePackageDiscount(String text) =>
    _whole(text.trim().replaceFirst(RegExp(r'%$'), ''), 1, 99);

/// The hours the coach typed, or null when it isn't a whole number from 2 to
/// 100.
int? parsePackageHours(String text) =>
    _whole(text, minPackageHours, maxPackageHours);

/// The weeks the coach typed, or null when it isn't a whole number from 4 to
/// 104.
int? parsePackageWeeks(String text) =>
    _whole(text, minPackageWeeks, maxPackageWeeks);

/// The price the coach typed for a package of [hours], in cents ("750",
/// "955.50", "S$1,000"), or null when it isn't a price of up to S$1,000 an
/// hour.
int? parsePackagePriceCents(String text, int hours) {
  final plain = text
      .trim()
      .replaceFirst(RegExp(r'^(S\$|\$)', caseSensitive: false), '')
      .replaceAll(',', '')
      .trim();
  final m = RegExp(r'^(\d{1,6})(?:\.(\d{1,2}))?$').firstMatch(plain);
  if (m == null) return null;
  final cents =
      int.parse(m[1]!) * 100 + int.parse((m[2] ?? '0').padRight(2, '0'));
  return cents <= hours * maxPackageCentsAnHour ? cents : null;
}
