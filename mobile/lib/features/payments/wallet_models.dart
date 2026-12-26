import '../../core/models/id_check_row.dart';
import '../../core/models/json_fields.dart';

/// The coach's wallet (`GET /api/v1/coach/wallet`; docs/requirements.md,
/// "Payouts and earnings"): what can be withdrawn now, what is still waiting
/// out a lesson's 48 hours, and the latest withdrawals and earnings.
class Wallet {
  const Wallet({
    required this.availableCents,
    required this.pendingCents,
    required this.pending,
    this.disagreedLine,
    this.unpaidLine,
    required this.withdraw,
    required this.onTheWay,
    this.owedLine,
    this.movedCreditLine,
    required this.notice,
    required this.bankAccount,
    this.idCheck,
    required this.withdrawals,
    this.withdrawalsNextPage,
    required this.earnings,
  });

  /// What a withdrawal can take. Below zero after a chargeback the wallet
  /// couldn't cover; [owedLine] then says so.
  final int availableCents;
  final int pendingCents;

  /// One entry for each day pending money becomes available, soonest first.
  final List<PendingDay> pending;

  /// The part of what is pending that waits for HiCoach, ready-made by the
  /// backend ("S$76.12 waits until HiCoach decides about a lesson."); null
  /// when nothing does.
  final String? disagreedLine;

  /// "S\$80 for a lesson isn't paid yet. Your share is added once the student
  /// pays.", which is in neither figure; null when no student owes.
  final String? unpaidLine;
  final WithdrawOffer withdraw;

  /// Withdrawals asked for and not paid yet, as one amount.
  final MoneyOnTheWay? onTheWay;

  /// What a payment that went back to a student left the coach owing, ready-made
  /// by the backend ("You owe S$80 for a payment that went back to a student.
  /// ..."); null when nothing is owed.
  final String? owedLine;

  /// "Credit from the old app adds nothing to your wallet.", for a while after a
  /// lesson that used some; null otherwise.
  final String? movedCreditLine;

  /// A line the API wants shown, such as that no money is sent on the test
  /// site.
  final String? notice;

  /// Where payouts go; null where payments are off (there is then no bank
  /// account to add, and [notice] says no money is sent).
  final WalletBankAccount? bankAccount;

  /// The row that opens "Your ID", while a first payout waits for it.
  final IdCheckRow? idCheck;

  /// Newest first.
  final List<WalletWithdrawal> withdrawals;

  /// The page with the withdrawals before these; null when there are none.
  final int? withdrawalsNextPage;

  /// The latest, newest first.
  final List<WalletEarning> earnings;

  bool get canWithdraw => withdraw.amountCents > 0;

  /// With [older] under the withdrawals shown. One made meanwhile moves the
  /// rest down one, so a row already shown can come again: it is left out.
  Wallet withOlder(WithdrawalsPage older) {
    final shown = {for (final w in withdrawals) w.id};
    return Wallet(
      availableCents: availableCents,
      pendingCents: pendingCents,
      pending: pending,
      disagreedLine: disagreedLine,
      unpaidLine: unpaidLine,
      withdraw: withdraw,
      onTheWay: onTheWay,
      owedLine: owedLine,
      movedCreditLine: movedCreditLine,
      notice: notice,
      bankAccount: bankAccount,
      idCheck: idCheck,
      withdrawals: [
        ...withdrawals,
        ...older.withdrawals.where((w) => !shown.contains(w.id)),
      ],
      withdrawalsNextPage: older.nextPage,
      earnings: earnings,
    );
  }

  factory Wallet.fromJson(Map<String, dynamic> json) {
    final onTheWay = jsonOptMap(json, 'on_the_way');
    final bankAccount = jsonOptMap(json, 'bank_account');
    return Wallet(
      availableCents: jsonInt(json, 'available_cents'),
      pendingCents: jsonInt(json, 'pending_cents'),
      pending: jsonList(json, 'pending', PendingDay.fromJson),
      // Newer than the rest: a backend from before it sends none.
      disagreedLine: json.containsKey('disagreed_line')
          ? jsonOptString(json, 'disagreed_line')
          : null,
      unpaidLine: json.containsKey('unpaid_line')
          ? jsonOptString(json, 'unpaid_line')
          : null,
      withdraw: WithdrawOffer.fromJson(jsonMap(json, 'withdraw')),
      onTheWay: onTheWay == null ? null : MoneyOnTheWay.fromJson(onTheWay),
      // Newer than the rest: a backend from before it sends none.
      owedLine: json.containsKey('owed_line')
          ? jsonOptString(json, 'owed_line')
          : null,
      movedCreditLine: json.containsKey('moved_credit_line')
          ? jsonOptString(json, 'moved_credit_line')
          : null,
      notice: jsonOptString(json, 'notice'),
      idCheck: IdCheckRow.maybe(json),
      bankAccount: bankAccount == null
          ? null
          : WalletBankAccount.fromJson(bankAccount),
      withdrawals: jsonList(json, 'withdrawals', WalletWithdrawal.fromJson),
      // Newer than the rest: a backend from before it sends none.
      withdrawalsNextPage: json.containsKey('withdrawals_next_page')
          ? jsonOptInt(json, 'withdrawals_next_page')
          : null,
      earnings: jsonList(json, 'earnings', WalletEarning.fromJson),
    );
  }
}

/// 20 of the coach's withdrawals (`GET /api/v1/coach/withdrawals`).
class WithdrawalsPage {
  const WithdrawalsPage({required this.withdrawals, required this.nextPage});

  final List<WalletWithdrawal> withdrawals;
  final int? nextPage;

  factory WithdrawalsPage.fromJson(Map<String, dynamic> json) =>
      WithdrawalsPage(
        withdrawals: jsonList(json, 'withdrawals', WalletWithdrawal.fromJson),
        nextPage: jsonOptInt(json, 'next_page'),
      );
}

/// Where the coach's payouts go, as the Wallet tab shows it.
class WalletBankAccount {
  const WalletBankAccount({required this.needed, required this.line});

  /// No bank account yet: withdrawing opens the bank account screen instead.
  final bool needed;

  /// "Withdrawals go to your DBS / POSB account ending 4321.", or "Add your bank
  /// account to withdraw." when [needed].
  final String line;

  factory WalletBankAccount.fromJson(Map<String, dynamic> json) =>
      WalletBankAccount(
        needed: jsonBool(json, 'needed'),
        line: jsonString(json, 'line'),
      );
}

/// Pending money that becomes available on one day.
class PendingDay {
  const PendingDay({required this.amountCents, required this.line});

  final int amountCents;

  /// "S$76.28 available from Mon 14 Dec".
  final String line;

  factory PendingDay.fromJson(Map<String, dynamic> json) {
    jsonDate(json, 'available_on');
    return PendingDay(
      amountCents: jsonInt(json, 'amount_cents'),
      line: jsonString(json, 'line'),
    );
  }
}

/// What withdrawing now would do.
class WithdrawOffer {
  const WithdrawOffer({
    required this.amountCents,
    required this.paidOn,
    required this.line,
    this.paidLine,
  });

  /// 0 when there is nothing to take.
  final int amountCents;

  /// The Sunday it would be paid, as midnight UTC of that date.
  final DateTime paidOn;

  /// "Withdraw by Sat 12 Dec, 11:59 pm to be paid on Sun 13 Dec."
  final String line;

  /// "To be paid on Sun 13 Dec.", or when a first payout waits for the coach's
  /// ID "To be paid on a Sunday, once HiCoach has checked your ID."; null from
  /// a server from before it.
  final String? paidLine;

  factory WithdrawOffer.fromJson(Map<String, dynamic> json) {
    jsonInstant(json, 'withdraw_by');
    return WithdrawOffer(
      amountCents: jsonInt(json, 'amount_cents'),
      paidOn: jsonDate(json, 'paid_on'),
      line: jsonString(json, 'line'),
      paidLine: json.containsKey('paid_line')
          ? jsonOptString(json, 'paid_line')
          : null,
    );
  }
}

class MoneyOnTheWay {
  const MoneyOnTheWay({required this.amountCents, required this.line});

  final int amountCents;

  /// "S$1,409.72 is to be paid on Sun 13 Dec."
  final String line;

  factory MoneyOnTheWay.fromJson(Map<String, dynamic> json) {
    jsonDate(json, 'paid_on');
    return MoneyOnTheWay(
      amountCents: jsonInt(json, 'amount_cents'),
      line: jsonString(json, 'line'),
    );
  }
}

class WalletWithdrawal {
  const WalletWithdrawal({
    required this.id,
    required this.amountCents,
    required this.paid,
    required this.line,
  });

  final String id;
  final int amountCents;

  /// Sent to the coach's bank; otherwise it is still to be paid.
  final bool paid;

  /// "To be paid on Sun 13 Dec", "Paid on Sun 6 Dec".
  final String line;

  factory WalletWithdrawal.fromJson(Map<String, dynamic> json) {
    jsonInstant(json, 'requested_at');
    jsonDate(json, 'paid_on');
    return WalletWithdrawal(
      id: jsonString(json, 'id'),
      amountCents: jsonInt(json, 'amount_cents'),
      paid: jsonString(json, 'status') == 'paid',
      line: jsonString(json, 'line'),
    );
  }
}

class WalletEarning {
  const WalletEarning({
    required this.id,
    required this.amountCents,
    required this.title,
    required this.earnedAt,
    required this.datedOn,
    required this.availableOn,
    this.waitingLine,
  });

  final String id;

  /// After HiCoach's fee.
  final int amountCents;

  /// "Lesson with Alex Tan", "Late cancellation charge, James Wong".
  final String title;
  final DateTime earnedAt;

  /// The day the row shows (midnight UTC of that date): the lesson's or
  /// class's own day, which a charge after midnight would otherwise move on.
  final DateTime datedOn;

  /// The day it can be withdrawn, while it is still pending (midnight UTC of
  /// that date); null once it is available.
  final DateTime? availableOn;

  /// Said in place of that day: "waits for HiCoach's decision", for a lesson
  /// disagreed about, or "available from 5:00 pm today" on the day itself; null
  /// otherwise.
  final String? waitingLine;

  bool get pending => availableOn != null || waitingLine != null;

  factory WalletEarning.fromJson(Map<String, dynamic> json) => WalletEarning(
    id: jsonString(json, 'id'),
    amountCents: jsonInt(json, 'amount_cents'),
    title: jsonString(json, 'title'),
    earnedAt: jsonInstant(json, 'earned_at'),
    datedOn: jsonDate(json, 'dated_on'),
    availableOn: jsonOptDate(json, 'available_on'),
    waitingLine: json.containsKey('waiting_line')
        ? jsonOptString(json, 'waiting_line')
        : null,
  );
}
