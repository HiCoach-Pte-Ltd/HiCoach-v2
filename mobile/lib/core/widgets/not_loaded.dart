import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../api/api_error.dart';

/// Why a screen has nothing to show: [failed] with "Try again", or, for
/// something this login doesn't have (`404`), the API's sentence with a way on,
/// because asking again gives the same answer.
class HcNotLoaded extends StatelessWidget {
  const HcNotLoaded({
    super.key,
    required this.error,
    required this.failed,
    required this.onRetry,
    required this.wayOnLabel,
    required this.wayOn,
  });

  final Object? error;

  /// "Couldn't load this lesson."
  final String failed;
  final VoidCallback onRetry;

  /// "Go to your lessons", and its address.
  final String wayOnLabel;
  final String wayOn;

  @override
  Widget build(BuildContext context) {
    final missing = switch (error) {
      ApiError(status: 404, :final message) => message,
      _ => null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // It takes the place of "Loading", so it is said by itself.
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            missing ?? failed,
            textAlign: TextAlign.center,
            style: HiCoachText.bodyStrong.copyWith(color: context.colors.ink),
          ),
        ),
        const SizedBox(height: HiCoachShape.space16),
        OutlinedButton(
          onPressed: missing == null ? onRetry : () => context.go(wayOn),
          child: Text(missing == null ? 'Try again' : wayOnLabel),
        ),
      ],
    );
  }
}
