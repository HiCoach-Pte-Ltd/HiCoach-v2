import 'package:video_player/video_player.dart';

/// A player for a picked video in the browser (its path is a `blob:`
/// address), to read its length.
VideoPlayerController videoControllerFor(String path) =>
    VideoPlayerController.networkUrl(Uri.parse(path));
