import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_client.dart';
import '../../core/models/json_fields.dart';

// The coach's own promo codes (docs/api/README.md, "Promo codes"; slice 11,
// piece 12). Every word is the backend's and is shown as it is; what a code
// takes off and brings is worked out there only.

const _path = '/api/v1/coach/promo_codes';

/// One of the coach's codes, in the API's lines.
class PromoCode {
  PromoCode.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      code = jsonString(j, 'code'),
      discountLine = jsonString(j, 'discount_line'),
      coversLine = jsonString(j, 'covers_line'),
      lines = jsonStrings(j, 'lines'),
      usedLine = jsonString(j, 'used_line'),
      receiveLine = jsonOptString(j, 'receive_line'),
      running = jsonString(j, 'state') == 'running',
      stateLine = jsonString(j, 'state_line'),
      canStop = jsonBool(j, 'can_stop');

  final String id;

  /// "SUMMER10".
  final String code;

  /// "50% off", "S$10 off".
  final String discountLine;

  /// "Lessons only" or "Lessons and packages".
  final String coversLine;

  /// What it does on a weekly lesson, and "New students only".
  final List<String> lines;

  /// "Not used yet", "Used 3 of 10 times".
  final String usedLine;

  /// What a 1-hour lesson then costs the student and brings the coach; null
  /// for a coach with no rate yet.
  final String? receiveLine;

  /// False once it is stopped or past its last day.
  final bool running;

  /// "Running", "Can be typed until Sun 31 Jan", "Stopped on Tue 22 Dec".
  final String stateLine;
  final bool canStop;
}

/// One choice of the form with the value the API takes back.
class PromoChoice {
  PromoChoice.fromJson(Map<String, dynamic> j)
    : value = jsonString(j, 'value'),
      label = jsonString(j, 'label');

  final String value;
  final String label;
}

/// A kind of discount: `percent` ("A percentage off") or `amount`.
class PromoKind {
  PromoKind.fromJson(Map<String, dynamic> j)
    : value = jsonString(j, 'value'),
      label = jsonString(j, 'label'),
      valueLabel = jsonString(j, 'value_label');

  final String value;
  final String label;

  /// The name of the box the number is typed in: "Percentage".
  final String valueLabel;
}

/// What a code works on: lessons only, or the coach's packages too.
class PromoCover {
  PromoCover.fromJson(Map<String, dynamic> j)
    : packages = jsonBool(j, 'packages'),
      label = jsonString(j, 'label');

  final bool packages;
  final String label;
}

/// The words of the "New code" form.
class PromoForm {
  PromoForm.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      codeLabel = jsonString(j, 'code_label'),
      codeHint = jsonString(j, 'code_hint'),
      kindLabel = jsonString(j, 'kind_label'),
      kinds = _choices(j, 'kinds', PromoKind.fromJson),
      coversLabel = jsonString(j, 'covers_label'),
      covers = _choices(j, 'covers', PromoCover.fromJson),
      weeklyLabel = jsonString(j, 'weekly_label'),
      weekly = _choices(j, 'weekly', PromoChoice.fromJson),
      weeksLabel = jsonString(j, 'weeks_label'),
      mostWeeks = jsonInt(j, 'most_weeks'),
      newStudentsLabel = jsonString(j, 'new_students_label'),
      newStudentsHint = jsonString(j, 'new_students_hint'),
      maxUsesLabel = jsonString(j, 'max_uses_label'),
      endsOnLabel = jsonString(j, 'ends_on_label'),
      saveLabel = jsonString(j, 'save_label');

  final String title;
  final String codeLabel;
  final String codeHint;
  final String kindLabel;
  final List<PromoKind> kinds;
  final String coversLabel;
  final List<PromoCover> covers;
  final String weeklyLabel;

  /// `first`, `every`, or `weeks` with a number of weeks.
  final List<PromoChoice> weekly;
  final String weeksLabel;

  /// The most weeks a "set number of weeks" can be: 52.
  final int mostWeeks;
  final String newStudentsLabel;
  final String newStudentsHint;
  final String maxUsesLabel;
  final String endsOnLabel;
  final String saveLabel;
}

/// A list of choices; one with nothing to choose from can't be shown.
List<T> _choices<T>(
  Map<String, dynamic> j,
  String key,
  T Function(Map<String, dynamic>) read,
) {
  final list = jsonList(j, key, read);
  if (list.isEmpty) throw FormatException('"$key" must not be empty');
  return list;
}

/// The words of the question asked before a code is stopped.
class PromoStop {
  PromoStop.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      line = jsonString(j, 'line'),
      yes = jsonString(j, 'yes'),
      no = jsonString(j, 'no');

  final String label;
  final String line;
  final String yes;
  final String no;
}

/// `GET /api/v1/coach/promo_codes`: the whole screen. Making a code and
/// stopping one answer with it too.
class PromoCodes {
  PromoCodes.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      introLine = jsonString(j, 'intro_line'),
      emptyLine = jsonString(j, 'empty_line'),
      addLabel = jsonString(j, 'add_label'),
      codes = jsonList(j, 'codes', PromoCode.fromJson),
      form = PromoForm.fromJson(jsonMap(j, 'form')),
      stop = PromoStop.fromJson(jsonMap(j, 'stop'));

  final String title;
  final String introLine;
  final String emptyLine;
  final String addLabel;

  /// The newest first.
  final List<PromoCode> codes;
  final PromoForm form;
  final PromoStop stop;
}

/// What a discount would bring, as the coach types it.
class PromoPreview {
  PromoPreview.fromJson(Map<String, dynamic> j)
    : discountLine = jsonString(j, 'discount_line'),
      receiveLine = jsonOptString(j, 'receive_line');

  final String discountLine;
  final String? receiveLine;
}

final promoCodesProvider =
    AsyncNotifierProvider.autoDispose<PromoCodesController, PromoCodes>(
      PromoCodesController.new,
      // A failure shows Try again rather than retrying unseen.
      retry: (_, _) => null,
    );

class PromoCodesController extends AsyncNotifier<PromoCodes> {
  @override
  Future<PromoCodes> build() async =>
      PromoCodes.fromJson(await ref.watch(apiClientProvider).get(_path));

  /// Makes a code from [fields] (`code`, `percent_off` or
  /// `amount_off_cents`, `packages`, `weekly`, `weeks`, `new_students_only`,
  /// `max_uses`, `ends_on`). Throws ApiError with the API's sentence when it
  /// is refused.
  Future<void> add(Map<String, Object> fields) =>
      _apply(ref.read(apiClientProvider).post(_path, body: fields));

  /// Stops code [id]: nobody can type it from then on.
  Future<void> stop(String id) =>
      _apply(ref.read(apiClientProvider).delete('$_path/$id'));

  Future<void> _apply(Future<Map<String, dynamic>> call) async {
    final codes = PromoCodes.fromJson(await call);
    if (ref.mounted) state = AsyncData(codes);
  }
}

/// What [discount] (`percent_off` or `amount_off_cents`) would bring.
/// Nothing is saved. Throws ApiError with the API's sentence when it is
/// outside what a code can take off.
Future<PromoPreview> fetchPromoPreview(
  ApiClient api,
  MapEntry<String, int> discount,
) async => PromoPreview.fromJson(
  await api.get('$_path/preview', query: {discount.key: '${discount.value}'}),
);
