import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/ink_band.dart' show lightStatusBar;
import 'booking_coach.dart' show inkFocusRing;

/// Makes the player for a coach's showcase video. Tests replace it, so no
/// test reaches the bucket.
final coachVideoPlayerProvider = Provider<VideoPlayerController Function(Uri)>(
  (_) => VideoPlayerController.networkUrl,
);

/// The app's own words, as the API sends none for the app (hicoach.app's
/// page asks for a reload instead). Opening the coach's page again reads the
/// screen again, which hands out a new signed link.
const coachVideoFailed =
    "This video didn't load. Go back and open the coach's page again.";

/// Opens the coach's showcase video. Nothing of it loads before this.
Future<void> openCoachVideo(BuildContext context, {required String url}) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CoachVideoScreen(url: url),
      ),
    );

/// The showcase video on Ink, with play and pause. On a phone it plays
/// because its button was pressed. In the browser it opens paused on Play:
/// a browser may refuse a play() made after the load, outside the press
/// (Safari's NotAllowedError), and video_player reports that as an error.
/// A link that ran out or a file the phone can't play says
/// [coachVideoFailed] with the way back.
class CoachVideoScreen extends ConsumerStatefulWidget {
  const CoachVideoScreen({super.key, required this.url});

  final String url;

  @override
  ConsumerState<CoachVideoScreen> createState() => _CoachVideoState();
}

class _CoachVideoState extends ConsumerState<CoachVideoScreen> {
  VideoPlayerController? _player;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final uri = Uri.tryParse(widget.url);
    if (uri == null) {
      _failed = true;
      return;
    }
    _player = ref.read(coachVideoPlayerProvider)(uri)..addListener(_changed);
    _start();
  }

  @override
  void dispose() {
    _player
      ?..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final player = _player!;
    try {
      await player.initialize();
      if (mounted && !ref.read(isWebProvider)) await player.play();
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// An error while it plays, such as the link running out mid-way.
  void _changed() {
    if (_player!.value.hasError && !_failed) setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final player = _player;
    return Scaffold(
      backgroundColor: c.ink,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: lightStatusBar,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.all(HiCoachShape.space8),
                  child: IconButton(
                    tooltip: 'Back',
                    style: inkFocusRing(c),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: _failed || player == null
                      ? _failure(c)
                      : ValueListenableBuilder(
                          valueListenable: player,
                          builder: (context, value, _) => value.isInitialized
                              ? _playing(c, player, value)
                              : CircularProgressIndicator(
                                  color: c.emerald400,
                                  semanticsLabel: 'Loading',
                                ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _failure(HiCoachColors c) => SingleChildScrollView(
    padding: const EdgeInsets.all(HiCoachShape.margin),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: HiCoachShape.space16,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            coachVideoFailed,
            textAlign: TextAlign.center,
            style: HiCoachText.bodyStrong.copyWith(color: c.paper),
          ),
        ),
        OutlinedButton(
          style: inkFocusRing(c, rest: BorderSide(color: c.line)),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Back'),
        ),
      ],
    ),
  );

  Widget _playing(
    HiCoachColors c,
    VideoPlayerController player,
    VideoPlayerValue value,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: HiCoachShape.space12,
    children: [
      Flexible(
        child: AspectRatio(
          aspectRatio: value.aspectRatio,
          child: VideoPlayer(player),
        ),
      ),
      IconButton(
        key: const ValueKey('coach-video-play'),
        tooltip: value.isPlaying ? 'Pause' : 'Play',
        style: inkFocusRing(c),
        iconSize: 32,
        onPressed: value.isPlaying ? player.pause : player.play,
        icon: Icon(
          value.isPlaying ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
          color: c.paper,
        ),
      ),
    ],
  );
}
