import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/app_line.dart';
import 'app/providers.dart';
import 'app/theme/hicoach_theme.dart';
import 'core/crash_reports.dart';

void main() {
  // Reaches the icon styles the app doesn't draw, so the build shrinks their
  // fonts (see unusedSymbolStylesKeptSmall).
  if (unusedSymbolStylesKeptSmall.any((icon) => icon.codePoint == 0)) return;
  runWithCrashReports(
    () => runApp(
      const ProviderScope(
        observers: [UnreadableAnswers()],
        retry: retryLoading,
        child: HiCoachApp(),
      ),
    ),
    server: apiBaseUrl,
  );
}
