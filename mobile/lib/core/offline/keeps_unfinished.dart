import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../auth/session_controller.dart';
import '../auth/token_store.dart';
import 'last_loaded.dart';

/// A form that has back what was put in it after the phone closed the app
/// behind another one, when it is opened again within a day. It is kept with
/// its login as the app is put away, and deleted once the form is left (sent,
/// or on purpose); signing out deletes it too.
///
/// Never for money, a card, a password, a code or anything about a child.
mixin KeepsUnfinished<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Where it is kept: a store that signing out clears.
  Provider<TokenStore> get keptIn;

  /// What to keep now. Empty keeps nothing: nothing is unfinished, or it is on
  /// its way and may arrive.
  Map<String, dynamic> toKeep();

  /// Puts [kept] back in the form.
  void bringBack(Map<String, dynamic> kept);

  late final TokenStore _store;
  late final AppLifecycleListener _hiding;

  @override
  void initState() {
    super.initState();
    _store = ref.read(keptIn);
    _hiding = AppLifecycleListener(onHide: _keep);
    _read();
  }

  @override
  void dispose() {
    _hiding.dispose();
    _forget();
    super.dispose();
  }

  String? get _login => switch (ref.read(sessionControllerProvider)) {
    SignedIn(:final user) => user.id,
    _ => null,
  };

  Future<void> _keep() async {
    final login = _login;
    final json = toKeep();
    if (login == null || json.isEmpty) return _forget();
    await LastLoaded.keep(
      _store,
      userId: login,
      json: json,
      at: ref.read(phoneClockProvider)(),
    );
  }

  Future<void> _forget() async {
    try {
      await _store.clear();
    } on Object {
      // Kept with its login, and for a day at most.
    }
  }

  Future<void> _read() async {
    final login = _login;
    if (login == null) return;
    final kept = await LastLoaded.read(_store, login);
    if (kept == null || !mounted) return;
    final age = ref.read(phoneClockProvider)().difference(kept.savedAt);
    if (age > const Duration(days: 1)) return _forget();
    setState(() => bringBack(kept.json));
  }
}
