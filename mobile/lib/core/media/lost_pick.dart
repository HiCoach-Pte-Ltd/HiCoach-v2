import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/install_referrer.dart' show isAndroidProvider;
import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../auth/session_controller.dart';
import '../auth/token_store.dart';
import '../offline/last_loaded.dart';
import '../widgets/avatar.dart' show shownPixels;
import '../widgets/whole_text.dart';
import 'media_picker.dart';

/// A page that opens Android's photo picker. Android can close HiCoach under
/// it, and then hands the photo over only when asked. The page and the time are
/// kept as the picker opens, so that the photo is offered only to the same
/// login, on the same page, within [_offered]. Anything else is thrown away.
/// An iPhone and a browser do nothing here.
mixin OffersLostPick<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  static const _offered = Duration(minutes: 10);

  /// Tells this page from every other one that picks, such as the same form of
  /// another lesson.
  String get pickPage;

  /// What was picked before Android closed the app, until it is used or left.
  LostPick? lostPick;

  @override
  void initState() {
    super.initState();
    if (ref.read(isAndroidProvider)) _look();
  }

  String? get _login => switch (ref.read(sessionControllerProvider)) {
    SignedIn(:final user) => user.id,
    _ => null,
  };

  /// Opens the picker with [pick], and remembers where that was.
  Future<P?> pickHere<P>(Future<P?> Function() pick) async {
    final login = _login;
    if (ref.read(isAndroidProvider) && login != null) {
      final store = ref.read(pickingStoreProvider);
      final at = ref.read(phoneClockProvider)();
      // An older one must not be taken for this one.
      await _lost();
      await LastLoaded.keep(
        store,
        userId: login,
        json: {'page': pickPage},
        at: at,
      );
    }
    return pick();
  }

  void leaveLostPick() => setState(() => lostPick = null);

  Future<LostPick?> _lost() async {
    try {
      return await ref.read(mediaPickerProvider).lost();
    } on Object {
      return null;
    }
  }

  Future<void> _look() async {
    final TokenStore store = ref.read(pickingStoreProvider);
    final login = _login;
    final now = ref.read(phoneClockProvider)();
    final kept = login == null ? null : await LastLoaded.read(store, login);
    if (!mounted) return;
    final lost = await _lost();
    try {
      await store.clear();
    } on Object {
      // Kept with its login and its time, and the photo is gone already.
    }
    if (kept == null || lost == null || !mounted) return;
    final age = now.difference(kept.savedAt);
    if (kept.json['page'] != pickPage || age.isNegative || age > _offered) {
      return;
    }
    setState(() => lostPick = lost);
  }
}

/// "The photo you picked is still here.", with the photo, so that nobody adds
/// one they don't mean.
class LostPickOffer extends StatelessWidget {
  const LostPickOffer({
    super.key,
    required this.pick,
    required this.onAdd,
    required this.onLeave,
  });

  final LostPick pick;

  /// Null while something else is being sent.
  final VoidCallback? onAdd;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final photo = pick.photo;
    final what = photo == null ? 'video' : 'photo';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space12,
      children: [
        if (photo != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            child: Image.memory(
              photo.bytes,
              width: 64,
              height: 64,
              fit: BoxFit.cover,
              cacheWidth: shownPixels(context, 64),
              semanticLabel: 'The photo you picked',
              errorBuilder: (_, _, _) => const SizedBox.square(dimension: 64),
            ),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  'The $what you picked is still here.',
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
              ),
              Wrap(
                spacing: HiCoachShape.space8,
                children: [
                  TextButton(
                    onPressed: onAdd,
                    child: HcWholeWords('Add this $what'),
                  ),
                  TextButton(
                    onPressed: onLeave,
                    child: HcWholeWords(
                      'Leave it out',
                      semanticsLabel: 'Leave this $what out',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
