import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/models/json_fields.dart';

/// The last step of connecting Google Calendar, on the way back from Google's
/// page to [screen], the coach's or the student's calendar screen. Google's
/// answer comes back through the browser, sealed ([code]); the app sends it
/// with its own sign-in, so it connects only the person who asked. Then
/// [screen] opens with what happened.
class FinishGoogleScreen extends ConsumerStatefulWidget {
  const FinishGoogleScreen({
    super.key,
    required this.code,
    required this.screen,
  });

  final String code;
  final String screen;

  @override
  ConsumerState<FinishGoogleScreen> createState() => _FinishGoogleScreenState();
}

class _FinishGoogleScreenState extends ConsumerState<FinishGoogleScreen> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _finish();
  }

  Future<void> _finish() async {
    try {
      final json = await ref
          .read(apiClientProvider)
          .post(
            '/api/v1/calendar/google/finish',
            body: {'finish_code': widget.code},
          );
      final result = jsonString(json, 'result');
      if (!mounted) return;
      context.go(
        Uri(
          path: widget.screen,
          queryParameters: {'calendar': result},
        ).toString(),
      );
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(HiCoachShape.margin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: HiCoachShape.space16,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _failed
                        ? "Couldn't finish connecting Google Calendar."
                        : 'Connecting Google Calendar…',
                    textAlign: TextAlign.center,
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
                if (_failed) ...[
                  FilledButton(
                    onPressed: () {
                      setState(() => _failed = false);
                      _finish();
                    },
                    child: const Text('Try again'),
                  ),
                  TextButton(
                    onPressed: () => context.go(widget.screen),
                    child: const Text('Not now'),
                  ),
                ] else
                  CircularProgressIndicator(color: c.emerald700),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
