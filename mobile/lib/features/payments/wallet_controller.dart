import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../home/home_controller.dart';
import 'wallet_models.dart';

/// The coach's wallet; [WalletController.withdraw] takes what is available.
final walletProvider =
    AsyncNotifierProvider.autoDispose<WalletController, Wallet>(
      WalletController.new,
    );

class WalletController extends AsyncNotifier<Wallet> {
  @override
  Future<Wallet> build() async {
    final json = await ref.watch(apiClientProvider).get('/api/v1/coach/wallet');
    return Wallet.fromJson(json);
  }

  /// Withdraws everything available and shows the wallet as it now is.
  /// Throws ApiError (`409 nothing_to_withdraw`, with the API's message) when
  /// it is refused; the wallet stays as it was.
  Future<void> withdraw() async {
    final json = await ref
        .read(apiClientProvider)
        .post('/api/v1/coach/withdrawals');
    final wallet = Wallet.fromJson(json);
    if (!ref.mounted) return;
    state = AsyncData(wallet);
    // Home shows the wallet too.
    ref.invalidate(homeControllerProvider);
  }
}
