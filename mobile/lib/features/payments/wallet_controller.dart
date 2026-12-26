import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/shows_answer.dart';
import '../home/home_controller.dart';
import 'wallet_models.dart';

/// The coach's wallet; [WalletController.withdraw] takes what is available.
final walletProvider =
    AsyncNotifierProvider.autoDispose<WalletController, Wallet>(
      WalletController.new,
    );

class WalletController extends AsyncNotifier<Wallet> with ShowsAnswer<Wallet> {
  @override
  Future<Wallet> build() async {
    final json = await ref.watch(apiClientProvider).get('/api/v1/coach/wallet');
    return Wallet.fromJson(json);
  }

  /// Adds the 20 withdrawals before the ones shown. Throws ApiError when they
  /// can't be read; the wallet stays as it was.
  Future<void> showMoreWithdrawals() async {
    final wallet = state.value;
    final next = wallet?.withdrawalsNextPage;
    if (wallet == null || next == null) return;
    final older = WithdrawalsPage.fromJson(
      await ref
          .read(apiClientProvider)
          .get('/api/v1/coach/withdrawals', query: {'page': '$next'}),
    );
    // Read again meanwhile, the list starts over and this page may not follow.
    if (!ref.mounted || !identical(state.value, wallet)) return;
    state = AsyncData(wallet.withOlder(older));
  }

  /// Withdraws everything available and shows the wallet as it now is.
  /// Throws ApiError (`409 nothing_to_withdraw`, with the API's message) when
  /// it is refused; the wallet stays as it was. Answers the withdrawal made,
  /// which can be more than the wallet showed.
  Future<WalletWithdrawal> withdraw() async {
    final container = ref.container;
    final json = await ref
        .read(apiClientProvider)
        .post('/api/v1/coach/withdrawals');
    final wallet = Wallet.fromJson(json);
    if (ref.mounted) {
      showAnswer(wallet);
    } else {
      // Left, and perhaps opened again: that one reads what is left.
      container.invalidate(walletProvider);
    }
    // Home shows the wallet too, and the coach may be there by now.
    container.invalidate(homeControllerProvider);
    return wallet.withdrawals.first;
  }
}
