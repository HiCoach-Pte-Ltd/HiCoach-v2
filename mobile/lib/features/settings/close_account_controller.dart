import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';
import 'close_account_models.dart';

/// The "Close your account" screen, asked from the coach screens or from
/// the student and parent screens. An account is a login, so both answer
/// for the whole login; [CloseAccountController.close] closes it.
final closeAccountProvider = AsyncNotifierProvider.autoDispose
    .family<CloseAccountController, AccountClosure, Side>(
      CloseAccountController.new,
    );

class CloseAccountController extends AsyncNotifier<AccountClosure> {
  CloseAccountController(this.side);

  final Side side;

  String get _path => '/api/v1/${side.name}/account_closure';

  @override
  Future<AccountClosure> build() async =>
      AccountClosure.fromJson(await ref.watch(apiClientProvider).get(_path));

  /// Sends the word the person [typed]. Once the API has closed the account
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
