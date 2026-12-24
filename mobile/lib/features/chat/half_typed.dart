import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_controller.dart';
import '../../core/widgets/typed_text.dart';

/// What was typed in each chat and not sent, by the chat's id (the coach's app)
/// or the coach's address (the student's), for when they come back to it.
/// Gone once the app closes or somebody else signs in; a browser asks before a
/// refresh takes it.
class HalfTyped {
  final _words = <String, String>{};
  bool _over = false;

  String? operator [](String chat) => _words[chat];

  void operator []=(String chat, String words) {
    // An open chat closes after the sign-out that ended these.
    if (_over) return;
    words.trim().isEmpty ? _words.remove(chat) : _words[chat] = words;
    TypedText.askBeforeRefresh(this, unsaved: _words.isNotEmpty);
  }

  void end() {
    _over = true;
    TypedText.askBeforeRefresh(this, unsaved: false);
  }
}

final halfTypedProvider = Provider((ref) {
  ref.watch(
    sessionControllerProvider.select((s) => s is SignedIn ? s.user.id : null),
  );
  final halfTyped = HalfTyped();
  ref.onDispose(halfTyped.end);
  return halfTyped;
});
