import 'json_fields.dart';

/// The price to charge to receive the amount typed, in the API's words: "To
/// receive S$80, charge S$85." with the button's label, "Use S$85".
class PriceSuggestion {
  const PriceSuggestion({
    required this.line,
    required this.cents,
    required this.useLabel,
  });

  final String line;

  /// The suggested price: an hourly rate, or a whole package's price.
  final int cents;
  final String useLabel;

  /// Null when the API suggests nothing: the suggestion would pass the
  /// highest price allowed. Its three keys are null together.
  static PriceSuggestion? fromJson(Map<String, dynamic> json) {
    final line = jsonOptString(json, 'advice_line');
    final cents = jsonOptInt(json, 'suggested_cents');
    final label = jsonOptString(json, 'use_label');
    if (line == null && cents == null && label == null) return null;
    if (line == null || cents == null || label == null) {
      throw const FormatException(
        '"advice_line", "suggested_cents" and "use_label" must be null '
        'together',
      );
    }
    return PriceSuggestion(line: line, cents: cents, useLabel: label);
  }
}

/// What the API says under an hourly rate (`GET
/// /api/v1/coach/price_advice`): what the coach receives after HiCoach's
/// fee, and the rate to charge to receive the amount typed. The app shows
/// the sentences; it never works out a fee.
class PriceAdvice {
  const PriceAdvice({required this.receiveLine, required this.suggestion});

  /// "For a 1-hour lesson you receive S$76.12 after HiCoach's S$3.88 fee
  /// (3.6% + S$1)."
  final String receiveLine;
  final PriceSuggestion? suggestion;

  factory PriceAdvice.fromJson(Map<String, dynamic> json) => PriceAdvice(
    receiveLine: jsonString(json, 'receive_line'),
    suggestion: PriceSuggestion.fromJson(json),
  );
}
