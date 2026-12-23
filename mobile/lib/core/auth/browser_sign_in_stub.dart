import 'package:flutter/widgets.dart';

/// How far Apple's script has come.
enum AppleScript { loading, ready, blocked }

/// Phones have their own sign-in: nothing here is ever shown or asked there.
AppleScript appleScriptState() => AppleScript.blocked;

void loadAppleScript() {}

Widget googleButton({
  required String clientId,
  required double width,
  required ValueChanged<String?> onAnswer,
}) => const SizedBox.shrink();
