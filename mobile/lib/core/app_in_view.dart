import 'package:flutter/widgets.dart';

/// Whether the app, or its tab in a browser, can be seen. In the background
/// nothing asks the server by itself: what is on screen is read again when
/// the app comes back (AppFrame), and a push tells of what happens meanwhile.
bool get appInView => switch (WidgetsBinding.instance.lifecycleState) {
  AppLifecycleState.hidden ||
  AppLifecycleState.paused ||
  AppLifecycleState.detached => false,
  _ => true,
};
