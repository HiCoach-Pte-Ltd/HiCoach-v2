import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/media/bucket_upload.dart';
import '../../core/media/lost_pick.dart';
import '../../core/media/media_picker.dart';
import '../../core/widgets/avatar.dart' show shownPixels;
import '../../core/widgets/refusal.dart';
import '../../core/widgets/side_by_side.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/waiting.dart';
import '../../core/widgets/whole_text.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import 'id_check_controller.dart';

/// "Your ID": a picture of each side, from the camera or the phone's photos,
/// sent together to HiCoach's staff. Nothing leaves the phone before "Send to
/// HiCoach", and the pictures can't be opened again after it.
class IdCheckScreen extends ConsumerStatefulWidget {
  const IdCheckScreen({super.key});

  @override
  ConsumerState<IdCheckScreen> createState() => _IdCheckScreenState();
}

class _IdCheckScreenState extends ConsumerState<IdCheckScreen>
    with OffersLostPick {
  @override
  String get pickPage => 'id-check';

  /// The picture of each side, as the JPEG that is sent.
  final _jpegs = <String, Uint8List>{};
  bool _busy = false;
  bool _sending = false;
  String? _error;

  Future<void> _pick(
    String side,
    Future<PickedPhoto?> Function() pick, {
    required String failed,
  }) async {
    final photo = await pickOrSay(
      () => pickHere(pick),
      failed: () {
        if (mounted) setState(() => _error = failed);
      },
    );
    if (photo != null && mounted) await _use(side, photo);
  }

  Future<void> _use(String side, PickedPhoto photo) async {
    setState(() {
      lostPick = null;
      _busy = true;
      _error = null;
    });
    final jpeg = await compute(plainPhoto, photo.bytes);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (jpeg == null) {
        _error = "This photo can't be read. Pick a JPG or PNG.";
      } else {
        _jpegs[side] = jpeg;
      }
    });
  }

  Future<void> _send() async {
    setState(() {
      _busy = _sending = true;
      _error = null;
    });
    String? error;
    try {
      await ref.read(idCheckProvider.notifier).send(Map.of(_jpegs));
      _jpegs.clear();
    } on ApiError catch (e) {
      error = e.message;
      // They arrived although the answer didn't, or staff ticked the ID.
      if (e.code == 'id_waiting' || e.code == 'id_checked') {
        error = null;
        _jpegs.clear();
        ref.invalidate(idCheckProvider);
      }
    } on UploadFailed catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = _sending = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(idCheckProvider);
    final page = state.value;
    if (page == null) {
      return SettingsPage(
        title: 'Your ID',
        children: [
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space40),
            child: state.hasError
                ? Column(
                    spacing: HiCoachShape.space16,
                    children: [
                      HcTold(
                        child: Text(
                          "Couldn't load this page.",
                          textAlign: TextAlign.center,
                          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => ref.invalidate(idCheckProvider),
                        child: const Text('Try again'),
                      ),
                    ],
                  )
                : const Center(child: HcWaiting()),
          ),
        ],
      );
    }

    // Nothing to send any more: they arrived although the answer didn't, or
    // another phone sent them. What was picked and why it failed are over.
    if (page.button == null) {
      _jpegs.clear();
      _error = null;
    }
    final ready = page.sides.every((s) => _jpegs.containsKey(s.side));
    return SettingsPage(
      title: page.title,
      action: page.button == null
          ? null
          : FilledButton(
              key: const ValueKey('id-check-send'),
              onPressed: ready && !_busy ? _send : null,
              child: Text(_sending ? 'Sending…' : page.button!),
            ),
      children: [
        if (page.askedAgainLine case final line?) ...[
          Text(line, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
          const SizedBox(height: HiCoachShape.space16),
        ],
        HcTold(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space8,
            children: [
              for (final line in page.lines)
                Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
            ],
          ),
        ),
        for (final side in page.sides) ...[
          const SizedBox(height: HiCoachShape.space24),
          _side(side.side, side.label),
        ],
        if (_error case final error?) ...[
          const SizedBox(height: HiCoachShape.space16),
          HcRefusal(error),
        ],
      ],
    );
  }

  Widget _side(String side, String label) {
    final c = context.colors;
    final picker = ref.read(mediaPickerProvider);
    final jpeg = _jpegs[side];
    final lower = label.toLowerCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        Text(label, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
        if (jpeg != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            child: Image.memory(
              jpeg,
              height: 200,
              fit: BoxFit.contain,
              cacheHeight: shownPixels(context, 200),
              semanticLabel: 'Your picture of the $lower',
            ),
          ),
        // What Android kept of a picture when it closed HiCoach meanwhile. It
        // can't say which side it was.
        if (lostPick?.photo case final photo? when jpeg == null)
          TextButton(
            onPressed: _busy ? null : () => _use(side, photo),
            child: HcWholeWords('Use the last picture for the $lower'),
          ),
        HcSideBySide(
          spacing: HiCoachShape.space8,
          children: [
            OutlinedButton(
              key: ValueKey('id-$side-camera'),
              onPressed: _busy
                  ? null
                  : () => _pick(
                      side,
                      picker.takePhoto,
                      failed:
                          "Couldn't open the camera. Allow it for HiCoach in "
                          "your phone's settings, or pick a photo.",
                    ),
              child: HcWholeWords(
                'Take a photo',
                semanticsLabel: 'Take a photo of the $lower',
                textAlign: TextAlign.center,
              ),
            ),
            OutlinedButton(
              key: ValueKey('id-$side-photo'),
              onPressed: _busy
                  ? null
                  : () => _pick(
                      side,
                      picker.pickEvidencePhoto,
                      failed:
                          "Couldn't open that photo. Try again, or pick "
                          'another one.',
                    ),
              child: HcWholeWords(
                'Pick a photo',
                semanticsLabel: 'Pick a photo of the $lower',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
