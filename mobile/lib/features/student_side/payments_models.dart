import '../../core/models/json_fields.dart';

/// "Payments": what the login paid and what came back, in one year. Every word
/// is the server's (docs/api/README.md, "Payments").
class StudentPayments {
  StudentPayments.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      payerLine = jsonString(j, 'payer_line'),
      hint = jsonString(j, 'hint'),
      noneLine = jsonOptString(j, 'none_line'),
      oldAppLine = jsonOptString(j, 'old_app_line'),
      printLine = jsonOptString(j, 'print_line'),
      otherYears = [
        for (final year in j['other_years'] as List<dynamic>) year as int,
      ],
      months = jsonList(j, 'months', PaidMonth.fromJson);

  final String title;
  final String payerLine;
  final String hint;

  /// With nothing paid yet.
  final String? noneLine;

  /// For someone who paid for lessons in the old app.
  final String? oldAppLine;
  final String? printLine;
  final List<int> otherYears;
  final List<PaidMonth> months;
}

class PaidMonth {
  PaidMonth.fromJson(Map<String, dynamic> j)
    : name = jsonString(j, 'name'),
      totalLine = jsonString(j, 'total_line'),
      waysLine = jsonOptString(j, 'ways_line'),
      // An older server doesn't send it: no line.
      namesLine = j.containsKey('names_line')
          ? jsonOptString(j, 'names_line')
          : null,
      payments = jsonList(j, 'payments', PaidRow.fromJson);

  final String name;
  final String totalLine;

  /// "S$80 by card, S$750 by PayNow"; null when all of it was by card.
  final String? waysLine;

  /// "Ella S$150, Max S$320"; null unless it was for two people or more.
  final String? namesLine;
  final List<PaidRow> payments;
}

class PaidRow {
  PaidRow.fromJson(Map<String, dynamic> j)
    : day = jsonString(j, 'day'),
      title = jsonString(j, 'title'),
      who = jsonOptString(j, 'who'),
      lines = [for (final line in j['lines'] as List<dynamic>) line as String],
      amount = jsonString(j, 'amount');

  final String day;
  final String title;
  final String? who;
  final List<String> lines;

  /// "S$80", or "-S$40.50" for money that came back.
  final String amount;
}
