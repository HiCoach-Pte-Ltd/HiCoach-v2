import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';
import 'close_account_models.dart';

const _path = '/api/v1/coach/account_closure';

/// The "Close your account" screen; [CloseAccountController.close] closes
/// the account.
final closeAccountProvider =
    AsyncNotifierProvider.autoDispose<CloseAccountController, AccountClosure>(
      CloseAccountController.new,
    );

class CloseAccountController extends AsyncNotifier<AccountClosure> {
  @override
  Future<AccountClosure> build() async =>
      AccountClosure.fromJson(await ref.watch(apiClientProvider).get(_path));

  /// Sends the word the coach [typed]. Once the API has closed the account
  /// every sign-in has ended, so the app leaves for the sign-in screen with
  /// the API's sentence. Throws ApiError when it is refused (`422 close_word`,
  /// `409 close_outstanding`, with the API's message); nothing changes then.
  Future<void> close(String typed) async {
    final session = ref.read(sessionControllerProvider.notifier);
    final json = await ref
        .read(apiClientProvider)
        .post(_path, body: {'confirm': typed});
    await session.closed(jsonString(json, 'notice'));
  }
}
