import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/auth/session_controller.dart';
import '../../core/calendar/phone_calendar_sync.dart';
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
  Future<AccountClosure> build() async {
    final calendar = ref.read(phoneCalendarSyncProvider);
    // This app shows what becomes of unused credit, so credit doesn't stop it.
    final json = await ref
        .watch(apiClientProvider)
        .get(_path, query: {'ends_credit': '1'});
    // The HiCoach calendar is on this iPhone, which can look: with no events
    // of the person's in it, there is nothing to say.
    final own = jsonOptMap(json, 'own_events');
    final here = own != null && jsonBool(own, 'on_this_iphone');
    final none = here && !await calendar.ownEventsGo();
    return AccountClosure.fromJson(none ? {...json, 'own_events': null} : json);
  }

  /// Sends the word the person [typed], and which [credit] they read about
  /// ([ClosureConfirm.credit]). Once the API has closed the account every
  /// sign-in has ended, so the app leaves for the sign-in screen with the
  /// API's sentence. Throws ApiError when it is refused (`422 close_word`,
  /// `409 close_outstanding` or `close_credit_changed`, with the API's
  /// message); nothing changes then.
  Future<void> close(String typed, {String? credit}) async {
    final session = ref.read(sessionControllerProvider.notifier);
    final json = await ref
        .read(apiClientProvider)
        .post(_path, body: {'confirm': typed, 'credit': ?credit});
    await session.closed(jsonString(json, 'notice'));
  }
}
