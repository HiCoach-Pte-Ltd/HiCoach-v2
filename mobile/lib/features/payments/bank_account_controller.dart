import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../setup/setup_controller.dart';
import 'bank_account_models.dart';
import 'wallet_controller.dart';

const _path = '/api/v1/coach/bank_account';

/// The bank account screen; [BankAccountController.save] adds or replaces the
/// coach's bank account.
final bankAccountProvider =
    AsyncNotifierProvider.autoDispose<BankAccountController, BankAccountPage>(
      BankAccountController.new,
    );

class BankAccountController extends AsyncNotifier<BankAccountPage> {
  @override
  Future<BankAccountPage> build() async =>
      BankAccountPage.fromJson(await ref.watch(apiClientProvider).get(_path));

  /// Sends the account to the API, which saves it with Airwallex. Throws
  /// ApiError when it is refused (`422 bank_account_number` and the others in
  /// docs/api/README.md, with the API's message); nothing changes then.
  Future<void> save({
    required String bank,
    required String accountNumber,
    required String accountName,
  }) async {
    final json = await ref
        .read(apiClientProvider)
        .put(
          _path,
          body: {
            'bank': bank,
            'account_number': accountNumber,
            'account_name': accountName,
          },
        );
    final page = BankAccountPage.fromJson(json);
    if (!ref.mounted) return;
    state = AsyncData(page);
    // The Wallet tab says where payouts go, and may have been asking for one.
    ref.invalidate(walletProvider);
    // Home may have been asking for it too, for a coach from the old app.
    setupChanged(ref);
  }
}
