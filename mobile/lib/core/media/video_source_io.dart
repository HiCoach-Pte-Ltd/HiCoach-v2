import 'dart:io';

import 'package:video_player/video_player.dart';

/// A player for a picked video on a phone, to read its length.
VideoPlayerController videoControllerFor(String path) =>
    VideoPlayerController.file(File(path));
