import '../../core/models/json_fields.dart';

/// The "Close your account" screen (`GET /api/v1/coach/account_closure`;
/// docs/requirements.md, "A coach who leaves"). Every sentence is the API's:
/// what closing does, what HiCoach keeps, and either what the coach must
/// finish first or the word to type.
class AccountClosure {
  const AccountClosure({
    required this.title,
    required this.does,
    required this.ownEventsLine,
    required this.credit,
    required this.kept,
    required this.outstanding,
    required this.confirm,
  });

  final String title;
  final ClosureLines does;

  /// Beside [does] with Apple Calendar on: the events the person added to its
  /// HiCoach calendar go too. Null when there is nothing to say.
  final String? ownEventsLine;

  /// What becomes of the person's unused credit when they close. Null when they
  /// have none, or when it stops the closing.
  final ClosureLines? credit;
  final ClosureLines kept;

  /// Null when nothing is outstanding.
  final ClosureOutstanding? outstanding;

  /// Null while anything is outstanding: the coach can't close yet.
  final ClosureConfirm? confirm;

  factory AccountClosure.fromJson(Map<String, dynamic> json) {
    final outstanding = jsonOptMap(json, 'outstanding');
    final confirm = jsonOptMap(json, 'confirm');
    final ownEvents = jsonOptMap(json, 'own_events');
    // A server from before this has no such field.
    final credit = json['credit'] == null ? null : jsonMap(json, 'credit');
    return AccountClosure(
      title: jsonString(json, 'title'),
      does: ClosureLines.fromJson(jsonMap(json, 'does')),
      ownEventsLine: ownEvents == null ? null : jsonString(ownEvents, 'line'),
      credit: credit == null ? null : ClosureLines.fromJson(credit),
      kept: ClosureLines.fromJson(jsonMap(json, 'kept')),
      outstanding: outstanding == null
          ? null
          : ClosureOutstanding.fromJson(outstanding),
      confirm: confirm == null ? null : ClosureConfirm.fromJson(confirm),
    );
  }
}

/// A heading and its sentences.
class ClosureLines {
  const ClosureLines({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  factory ClosureLines.fromJson(Map<String, dynamic> json) => ClosureLines(
    title: jsonString(json, 'title'),
    lines: jsonStrings(json, 'lines'),
  );
}

class ClosureOutstanding {
  const ClosureOutstanding({
    required this.title,
    required this.line,
    required this.items,
  });

  final String title;
  final String line;
  final List<ClosureItem> items;

  factory ClosureOutstanding.fromJson(Map<String, dynamic> json) =>
      ClosureOutstanding(
        title: jsonString(json, 'title'),
        line: jsonString(json, 'line'),
        items: jsonList(json, 'items', ClosureItem.fromJson),
      );
}

/// One thing still outstanding, and where the coach deals with it.
class ClosureItem {
  const ClosureItem({
    required this.code,
    required this.line,
    required this.where,
    required this.address,
  });

  final String code;
  final String line;
  final String where;

  /// The app's screen where it is finished, as a notice's address; null when
  /// no screen does it, and the row is plain text.
  final String? address;

  factory ClosureItem.fromJson(Map<String, dynamic> json) => ClosureItem(
    code: jsonString(json, 'code'),
    line: jsonString(json, 'line'),
    where: jsonString(json, 'where'),
    address: jsonOptString(json, 'address'),
  );
}

/// The typed confirmation. The API checks the word; the app only sends it.
class ClosureConfirm {
  const ClosureConfirm({
    required this.label,
    required this.button,
    required this.line,
    required this.credit,
  });

  /// "Type CLOSE to confirm".
  final String label;

  /// "Close my account".
  final String button;

  /// "Closing can't be undone."
  final String line;

  /// Sent back with the word: which [AccountClosure.credit] was read.
  final String? credit;

  factory ClosureConfirm.fromJson(Map<String, dynamic> json) => ClosureConfirm(
    label: jsonString(json, 'label'),
    button: jsonString(json, 'button'),
    line: jsonString(json, 'line'),
    credit: json['credit'] == null ? null : jsonString(json, 'credit'),
  );
}
