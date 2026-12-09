import '../../core/models/json_fields.dart';

/// The packages the coach offers (`GET /api/v1/coach/packages`): hours of
/// one sport for one price. The API words every line; the app shows them.
class CoachPackages {
  const CoachPackages({
    required this.packages,
    required this.sports,
    required this.hoursChoices,
    required this.expiryWeeks,
    required this.upfrontAllowed,
    required this.upfrontLine,
  });

  final List<CoachPackage> packages;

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

  CoachPackage? find(String id) =>
      packages.where((p) => p.id == id).firstOrNull;

  factory CoachPackages.fromJson(Map<String, dynamic> json) => CoachPackages(
    packages: jsonList(json, 'packages', CoachPackage.fromJson),
    sports: jsonList(json, 'sports', PackageSport.fromJson),
    hoursChoices: _ints(json, 'hours_choices'),
    expiryWeeks: jsonInt(json, 'expiry_weeks'),
    upfrontAllowed: jsonBool(json, 'upfront_allowed'),
    upfrontLine: jsonOptString(json, 'upfront_line'),
  );
}

List<int> _ints(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is! List || v.any((e) => e is! int)) {
    throw FormatException('"$key" must be a list of whole numbers, got $v');
  }
  return v.cast<int>();
}

class CoachPackage {
  const CoachPackage({
    required this.id,
    required this.sportId,
    required this.sport,
    required this.hours,
    required this.priceCents,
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

  /// "You receive S$723.50 after the S$26.50 fee: …".
  final String receiveLine;

  bool get paused => status == 'paused';
  bool get upfront => payout == payoutUpfront;

  factory CoachPackage.fromJson(Map<String, dynamic> json) => CoachPackage(
    id: jsonString(json, 'id'),
    sportId: jsonString(json, 'sport_id'),
    sport: jsonString(json, 'sport'),
    hours: jsonInt(json, 'hours'),
    priceCents: jsonInt(json, 'price_cents'),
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
    required this.priceLine,
    required this.termsLine,
    required this.receiveLine,
  });

  final String title;
  final String priceLine;
  final String termsLine;
  final String receiveLine;

  factory PackagePreview.fromJson(Map<String, dynamic> json) => PackagePreview(
    title: jsonString(json, 'title'),
    priceLine: jsonString(json, 'price_line'),
    termsLine: jsonString(json, 'terms_line'),
    receiveLine: jsonString(json, 'receive_line'),
  );
}

const payoutPerLesson = 'per_lesson';
const payoutUpfront = 'upfront';

const minPackageHours = 2;
const maxPackageHours = 100;
const minPackageWeeks = 4;
const maxPackageWeeks = 104;

/// The least a package can cost, S$1.04, and the most for each of its hours,
/// S$1,000.
const minPackagePriceCents = 104;
const maxPackageCentsAnHour = 100000;

int? _whole(String text, int min, int max) {
  final n = int.tryParse(text.trim());
  return n != null && n >= min && n <= max ? n : null;
}

/// The hours the coach typed, or null when it isn't a whole number from 2 to
/// 100.
int? parsePackageHours(String text) =>
    _whole(text, minPackageHours, maxPackageHours);

/// The weeks the coach typed, or null when it isn't a whole number from 4 to
/// 104.
int? parsePackageWeeks(String text) =>
    _whole(text, minPackageWeeks, maxPackageWeeks);

/// The price the coach typed for a package of [hours], in cents ("750",
/// "955.50", "S$1,000"), or null when it isn't from S$1.04 to S$1,000 an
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
  return cents >= minPackagePriceCents && cents <= hours * maxPackageCentsAnHour
      ? cents
      : null;
}
