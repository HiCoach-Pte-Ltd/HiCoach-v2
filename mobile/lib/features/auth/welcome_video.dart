import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app/theme/hicoach_colors.dart';

/// The looping clip behind the welcome (sign-in) screen's top half
/// (docs/requirements.md, "Coach welcome screen"). Until a clip is added,
/// the file is missing and the screen keeps its plain Ink background.
const welcomeVideoAsset = 'assets/video/welcome.mp4';

/// Whether the app was built with the welcome clip.
final welcomeVideoAvailableProvider = FutureProvider<bool>((_) async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return manifest.listAssets().contains(welcomeVideoAsset);
  } on Object {
    return false;
  }
});

/// Draws the clip. [still] shows its first frame without playing, for people
/// who turned motion off. Tests swap this for a plain box.
typedef WelcomeVideoBuilder = Widget Function({required bool still});

final welcomeVideoBuilderProvider = Provider<WelcomeVideoBuilder>(
  (_) =>
      ({required bool still}) => _LoopingVideo(still: still),
);

/// The clip, filling its space, under an Ink veil so the words on it stay
/// readable; nothing when there is no clip.
class WelcomeBackdrop extends ConsumerWidget {
  const WelcomeBackdrop({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(welcomeVideoAvailableProvider).value ?? false;
    if (!available) return const SizedBox.shrink();
    final still = MediaQuery.disableAnimationsOf(context);
    final build = ref.watch(welcomeVideoBuilderProvider);
    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          build(still: still),
          // A flat veil, not a gradient (docs/brand.md): Paper text on it
          // stays readable over any frame.
          ColoredBox(color: context.colors.ink.withValues(alpha: 0.55)),
        ],
      ),
    );
  }
}

class _LoopingVideo extends StatefulWidget {
  const _LoopingVideo({required this.still});

  final bool still;

  @override
  State<_LoopingVideo> createState() => _LoopingVideoState();
}

class _LoopingVideoState extends State<_LoopingVideo> {
  late final VideoPlayerController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.asset(
      welcomeVideoAsset,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _start();
  }

  Future<void> _start() async {
    try {
      // Muted first: browsers only play a video by themselves when it is.
      await _controller.setVolume(0);
      await _controller.setLooping(true);
      await _controller.initialize();
      if (!mounted) return;
      setState(() => _ready = true);
      if (!widget.still) await _controller.play();
    } on Object {
      // No clip after all, or the device can't play it: the Ink stays.
    }
  }

  @override
  void didUpdateWidget(_LoopingVideo old) {
    super.didUpdateWidget(old);
    if (!_ready || old.still == widget.still) return;
    widget.still ? _controller.pause() : _controller.play();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    final size = _controller.value.size;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: VideoPlayer(_controller),
        ),
      ),
    );
  }
}
