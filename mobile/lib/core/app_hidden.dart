import 'package:flutter/widgets.dart';

/// Whether nobody can see the app: another app is in front, or its browser tab
/// is covered by another. What the app asks by itself waits until it is back,
/// so an app left behind doesn't count as used and keep somebody signed in
/// (P37).
bool appIsHidden() => switch (WidgetsBinding.instance.lifecycleState) {
  AppLifecycleState.hidden ||
  AppLifecycleState.paused ||
  AppLifecycleState.detached => true,
  _ => false,
};
