import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_client.dart';
import '../../core/api/send_once.dart';
import '../../core/api/shows_answer.dart';
import '../../core/models/json_fields.dart';
import '../setup/setup_controller.dart';
import 'package_models.dart';

/// The packages the coach offers.
final packagesProvider =
    AsyncNotifierProvider.autoDispose<PackagesController, CoachPackages>(
      PackagesController.new,
    );

class PackagesController extends AsyncNotifier<CoachPackages>
    with ShowsAnswer<CoachPackages> {
  final _once = SendOnce();

  @override
  Future<CoachPackages> build() async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/packages');
    return CoachPackages.fromJson(json);
  }

  /// Adds a package at the price the preview showed ([shown]). Throws ApiError with the API's message when it is
  /// refused (`422 package_price`, `409 package_upfront`, …).
  Future<void> add({
    required String sportId,
    required int hours,
    required PackagePrice price,
    required int expiryWeeks,
    required String payout,
    String? shown,
  }) {
    final api = ref.read(apiClientProvider);
    final body = {
      'sport_id': sportId,
      'hours': hours,
      ...price.fields,
      'expiry_weeks': expiryWeeks,
      'payout': payout,
    };
    Set<String> ids(CoachPackages all) => {for (final p in all.packages) p.id};
    return _once(
      'package ${jsonEncode(body)}',
      before: switch (state.value) {
        final shown? => ids(shown),
        null => null,
      },
      now: () async => ids(await _read(api)),
      send: () => _apply(
        api.post('/api/v1/coach/packages', body: {...body, 'shown': ?shown}),
      ),
    );
  }

  /// Changes what is given: the price, the weeks, the payout, or the
  /// [status] (`active` or `paused`). It reaches later purchases only.
  Future<void> change(
    String id, {
    PackagePrice? price,
    int? expiryWeeks,
    String? payout,
    String? status,
    String? shown,
  }) => _apply(
    ref
        .read(apiClientProvider)
        .patch(
          '/api/v1/coach/packages/$id',
          body: {
            ...?price?.fields,
            'expiry_weeks': ?expiryWeeks,
            'payout': ?payout,
            'status': ?status,
            'shown': ?shown,
          },
        ),
  );

  /// Deletes it: it can't be bought again, and credit already bought stays.
  Future<void> remove(String id) =>
      _apply(ref.read(apiClientProvider).delete('/api/v1/coach/packages/$id'));

  /// Makes a link to the package for one of the coach's students (who
  /// learns and who pays), or for a new student when they are left out.
  /// Throws ApiError with the API's message when it is refused
  /// (`409 package_paused`, `422 link_student`).
  Future<PackageLinkSent> sendLink({
    required String packageId,
    String? learnerId,
    String? payerId,
  }) async {
    final api = ref.read(apiClientProvider);
    final body = {
      'package_id': packageId,
      'student': learnerId == null || payerId == null
          ? {'new': true}
          : {'learner_id': learnerId, 'payer_id': payerId},
    };
    Set<String> ids(CoachPackages all) => {
      for (final l in all.links)
        if (l.packageId == packageId) l.id,
    };
    late CoachPackages latest;
    final sent = await _once(
      'link ${jsonEncode(body)}',
      before: switch (state.value) {
        final shown? => ids(shown),
        null => null,
      },
      now: () async => ids(latest = await _read(api)),
      send: () async {
        final json = await api.post('/api/v1/coach/package_links', body: body);
        return PackageLinkSent.fromJson(jsonMap(json, 'link'));
      },
    );
    // The list of links sent is read again.
    if (ref.mounted) ref.invalidateSelf();
    return sent is PackageLinkSent
        ? sent
        : latest.links.firstWhere((l) => l.id == sent);
  }

  /// The packages and links as the API now has them, shown at once.
  Future<CoachPackages> _read(ApiClient api) async {
    final now = CoachPackages.fromJson(await api.get('/api/v1/coach/packages'));
    if (ref.mounted) {
      state = AsyncData(now);
      setupChanged(ref);
    }
    return now;
  }

  /// Cancels a link nobody has bought through: it closes for good.
  Future<void> cancelLink(String id) => _apply(
    ref.read(apiClientProvider).delete('/api/v1/coach/package_links/$id'),
  );

  Future<void> _apply(Future<Map<String, dynamic>> call) async {
    final json = await call;
    final packages = CoachPackages.fromJson(json);
    if (!ref.mounted) return;
    showAnswer(packages);
    setupChanged(ref);
  }
}

/// What a package would say: a new one of [hours] of [sportId], or the
/// coach's package [id] with a new price, weeks or payout, null for one that
/// stays. Throws ApiError with the API's message when it is refused.
Future<PackagePreview> fetchPackagePreview(
  ApiClient api, {
  String? id,
  String? sportId,
  int? hours,
  PackagePrice? price,
  int? expiryWeeks,
  String? payout,
}) async {
  final json = await api.get(
    '/api/v1/coach/packages/preview',
    query: {
      'id': ?id,
      'sport_id': ?sportId,
      if (hours != null) 'hours': '$hours',
      if (price != null)
        for (final MapEntry(:key, :value) in price.fields.entries)
          key: '$value',
      if (expiryWeeks != null) 'expiry_weeks': '$expiryWeeks',
      'payout': ?payout,
    },
  );
  return PackagePreview.fromJson(json);
}

/// How the coach prices a package: a typed price, or a percentage off the
/// hourly rate times the hours, which the API turns into the price (Joshua,
/// 20 Dec 2026).
sealed class PackagePrice {
  const PackagePrice();

  Map<String, Object> get fields;
}

class TypedPrice extends PackagePrice {
  const TypedPrice(this.cents);

  final int cents;

  @override
  Map<String, Object> get fields => {'price_cents': cents};
}

class DiscountPrice extends PackagePrice {
  const DiscountPrice(this.percent);

  final int percent;

  @override
  Map<String, Object> get fields => {'discount_percent': percent};
}
