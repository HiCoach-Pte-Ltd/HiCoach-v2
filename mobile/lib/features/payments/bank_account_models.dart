import '../../core/models/json_fields.dart';

/// The bank account screen (`GET /api/v1/coach/bank_account`;
/// docs/requirements.md, "Payouts and earnings"): the account payouts go to
/// now, whether one can be saved here, and the banks to pick from.
class BankAccountPage {
  const BankAccountPage({
    required this.currentLine,
    required this.replaceLine,
    required this.canSave,
    required this.keptLine,
    required this.banks,
  });

  /// "DBS / POSB account ending 4321"; null before the coach adds one.
  final String? currentLine;

  /// Said before one takes the place of another: when the first payout goes
  /// there. Null from a server that doesn't say it yet.
  final String? replaceLine;

  /// False where payments are off (no Airwallex keys): the screen then shows
  /// no form.
  final bool canSave;

  /// Where the account number is kept, ready-made by the backend.
  final String keptLine;

  /// In the order to show.
  final List<Bank> banks;

  factory BankAccountPage.fromJson(Map<String, dynamic> json) {
    final current = jsonOptMap(json, 'bank_account');
    return BankAccountPage(
      currentLine: current == null ? null : jsonString(current, 'line'),
      replaceLine: jsonOptString(json, 'replace_line'),
      canSave: jsonBool(json, 'can_save'),
      keptLine: jsonString(json, 'kept_line'),
      banks: jsonList(json, 'banks', Bank.fromJson),
    );
  }
}

class Bank {
  const Bank({
    required this.code,
    required this.name,
    required this.digitsLine,
  });

  /// What the API takes, such as `dbs`.
  final String code;

  /// "DBS / POSB".
  final String name;

  /// How long its account numbers are: "9 or 10 digits".
  final String digitsLine;

  factory Bank.fromJson(Map<String, dynamic> json) => Bank(
    code: jsonString(json, 'code'),
    name: jsonString(json, 'name'),
    digitsLine: jsonString(json, 'digits_line'),
  );
}
