import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/media/lost_pick.dart';
import '../../core/media/media_picker.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/avatar.dart' show shownPixels;
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/whole_text.dart';
import 'media_controller.dart';
import 'photo_crop_screen.dart';
import 'setup_scaffold.dart';

/// The longest showcase video (spec, "Coach profile picture and showcase
/// video"). Checked here: the server can't measure a video. Half a second
/// over still counts as 60 seconds, as phones round.
const maxVideoLength = Duration(milliseconds: 60500);

/// Step 3, the photo and showcase video: students see them first. The photo
/// is cropped square here; each file goes straight to HiCoach's storage and
/// shows at once. A new one replaces the old.
class PhotoStepScreen extends ConsumerStatefulWidget {
  const PhotoStepScreen({super.key});

  @override
  ConsumerState<PhotoStepScreen> createState() => _PhotoStepScreenState();
}

class _PhotoStepScreenState extends ConsumerState<PhotoStepScreen>
    with OffersLostPick {
  @override
  String get pickPage => 'profile';

  /// A call is on its way; [_sending] is the file being sent ("photo" or
  /// "video") while one is, with how much has gone.
  bool _busy = false;
  String? _sending;
  double _done = 0;
  String? _error;

  /// Which of the two the progress and [_error] are about ("photo" or
  /// "video"): they show under that one. Under the video, a photo that failed
  /// read as nothing having happened (issue 252).
  String _about = 'photo';

  Future<void> _run(
    Future<void> Function() call, {
    required String about,
    String? sending,
  }) async {
    setState(() {
      _busy = true;
      _about = about;
      _sending = sending;
      _done = 0;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await keepUntilDone(context, mediaProvider, call);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _sending = null;
        });
      }
    }
  }

  void _progress(double done) {
    if (mounted) setState(() => _done = done.clamp(0, 1));
  }

  void _notOpened(String what) {
    if (!mounted) return;
    setState(() {
      _error = "Couldn't open that $what. Try again, or pick another one.";
      _about = what;
    });
  }

  Future<void> _addPhoto() async {
    setState(() => _error = null);
    final picked = await pickOrSay(
      () => pickHere(ref.read(mediaPickerProvider).pickPhoto),
      failed: () => _notOpened('photo'),
    );
    if (picked != null && mounted) await _usePhoto(picked);
  }

  Future<void> _usePhoto(PickedPhoto picked) async {
    leaveLostPick();
    final square = await cropPhotoSquare(context, picked.bytes);
    if (square == null || !mounted) return;
    await _run(
      () => ref
          .read(mediaProvider.notifier)
          .uploadPhoto(square, onProgress: _progress),
      about: 'photo',
      sending: 'photo',
    );
  }

  Future<void> _addVideo(CoachMedia media) async {
    setState(() => _error = null);
    final video = await pickOrSay(
      () => pickHere(ref.read(mediaPickerProvider).pickVideo),
      failed: () => _notOpened('video'),
    );
    if (video != null && mounted) await _useVideo(media, video);
  }

  Future<void> _useVideo(CoachMedia media, PickedVideo video) async {
    leaveLostPick();
    final limit = media.limitFor('video');
    final length = video.length;
    final String? problem;
    if (video.contentType == null ||
        (limit != null && !limit.contentTypes.contains(video.contentType))) {
      problem = 'Pick an MP4 or MOV video.';
    } else if (limit != null && video.byteSize > limit.maxBytes) {
      problem = 'A video can be up to ${_megabytes(limit.maxBytes)} MB.';
    } else if (length == null) {
      problem = "Couldn't read how long this video is. Try an MP4 or MOV.";
    } else if (length > maxVideoLength) {
      problem =
          'A video can be up to 60 seconds. This one is '
          '${length.inSeconds} seconds.';
    } else {
      problem = null;
    }
    if (problem != null) {
      setState(() {
        _error = problem;
        _about = 'video';
      });
      return;
    }
    await _run(
      () => ref
          .read(mediaProvider.notifier)
          .uploadVideo(video, onProgress: _progress),
      about: 'video',
      sending: 'video',
    );
  }

  /// Asks first, then removes the [what] ('photo' or 'video').
  Future<void> _remove(String what) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: HcDialogWords('Remove your $what?'),
        content: const HcDialogWords(
          "Students won't see it any more. You can add another at any time.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: HcDialogWords('Remove $what', inset: HiCoachShape.space12),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(
      () => ref.read(mediaProvider.notifier).remove(what),
      about: what,
    );
  }

  static int _megabytes(int bytes) => (bytes / (1024 * 1024)).round();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(mediaProvider);
    final media = state.value;
    final both = media?.photoUrl != null && media?.videoUrl != null;
    final either = media?.photoUrl != null || media?.videoUrl != null;
    final onPath = !openedFromSettings(context);
    return SetupStepScaffold(
      title: 'Photo and showcase video',
      line: 'What students see first when they choose a coach.',
      action: !both
          ? either && onPath
                // What was added is kept; "Skip" alone read as if it weren't.
                ? FilledButton(
                    onPressed: _busy
                        ? null
                        : () => leaveSetupStep(context, skipped: true),
                    child: const Text('Continue'),
                  )
                : null
          : FilledButton(
              onPressed: _busy
                  ? null
                  : () =>
                        setupStepSaved(context, ref, 'Photo and video saved.'),
              child: Text(setupSaveLabel(context)),
            ),
      children: media == null
          ? [
              SetupLoading(
                error: state.error,
                onRetry: () => ref.invalidate(mediaProvider),
              ),
            ]
          : [
              const HcSectionLabel('Photo'),
              const SizedBox(height: HiCoachShape.space8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: HiCoachShape.space16,
                children: [
                  _PhotoPreview(url: media.photoUrl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'A clear photo of your face. You crop it square.',
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                        const SizedBox(height: HiCoachShape.space8),
                        Wrap(
                          spacing: HiCoachShape.space8,
                          children: [
                            OutlinedButton(
                              onPressed: _busy ? null : _addPhoto,
                              child: HcWholeWords(
                                media.photoUrl == null
                                    ? 'Add a photo'
                                    : 'Change photo',
                              ),
                            ),
                            if (media.photoUrl != null)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _remove('photo'),
                                child: const HcWholeWords('Remove photo'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (lostPick case (photo: final photo?, video: _) && final pick)
                LostPickOffer(
                  pick: pick,
                  onAdd: _busy ? null : () => _usePhoto(photo),
                  onLeave: leaveLostPick,
                ),
              ..._status('photo'),
              const SizedBox(height: HiCoachShape.space24),
              const HcSectionLabel('Showcase video'),
              const SizedBox(height: HiCoachShape.space8),
              Text(
                'Show yourself coaching: up to 60 seconds and '
                '${_megabytes(media.limitFor('video')?.maxBytes ?? 104857600)}'
                ' MB, MP4 or MOV.'
                '${onPath ? ' You can add it later.' : ''}',
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
              const SizedBox(height: HiCoachShape.space8),
              if (media.videoUrl != null)
                Row(
                  spacing: HiCoachShape.space8,
                  children: [
                    Icon(
                      Symbols.check_circle_rounded,
                      color: c.emerald700,
                      size: 20,
                    ),
                    Expanded(
                      child: Text(
                        'Video added',
                        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                      ),
                    ),
                  ],
                ),
              Wrap(
                spacing: HiCoachShape.space8,
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : () => _addVideo(media),
                    child: Text(
                      media.videoUrl == null ? 'Add a video' : 'Replace video',
                    ),
                  ),
                  if (media.videoUrl case final url?) ...[
                    TextButton(
                      onPressed: () =>
                          ref.read(sharingProvider).open(Uri.parse(url)),
                      child: const Text('Watch'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => _remove('video'),
                      child: const Text('Remove video'),
                    ),
                  ],
                ],
              ),
              if (lostPick case (photo: _, video: final video?) && final pick)
                LostPickOffer(
                  pick: pick,
                  onAdd: _busy ? null : () => _useVideo(media, video),
                  onLeave: leaveLostPick,
                ),
              ..._status('video'),
            ],
    );
  }

  /// How the upload is going and what went wrong, under the one ([kind]) it
  /// is about.
  List<Widget> _status(String kind) {
    if (_about != kind) return const [];
    final c = context.colors;
    return [
      if (_sending != null) ...[
        const SizedBox(height: HiCoachShape.space16),
        Text(
          'Sending your $_sending… ${(_done * 100).round()}%',
          style: HiCoachText.label.copyWith(color: c.ink),
        ),
        const SizedBox(height: HiCoachShape.space8),
        LinearProgressIndicator(
          value: _done,
          color: c.emerald600,
          backgroundColor: c.emerald100,
        ),
      ],
      if (_error != null) ...[
        const SizedBox(height: HiCoachShape.space12),
        HcRefusal(_error!),
      ],
    ];
  }
}

class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final placeholder = ColoredBox(
      color: c.emerald50,
      child: Center(
        child: Icon(Symbols.person_rounded, size: 40, color: c.emerald700),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      child: SizedBox.square(
        dimension: 96,
        child: url == null
            ? placeholder
            // The placeholder stays under the photo: in a browser a plain
            // picture that fails to load reports nothing and draws nothing.
            : Stack(
                fit: StackFit.expand,
                children: [
                  placeholder,
                  // As in HcAvatar: a plain picture takes a press of Tab.
                  ExcludeFocus(
                    child: Image.network(
                      url!,
                      fit: BoxFit.cover,
                      cacheWidth: shownPixels(context, 96),
                      semanticLabel: 'Your photo',
                      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
