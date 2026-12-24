import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../api/api_error.dart';
import 'told.dart';

/// Why a screen has nothing to show: [failed] with "Try again", or, for
/// something the API said no to ([refused]: not this login's, or a lesson
/// cancelled since), the API's sentence with a way on, because asking again
/// gives the same answer.
class HcNotLoaded extends StatelessWidget {
  const HcNotLoaded({
    super.key,
    required this.error,
    required this.failed,
    required this.onRetry,
    required this.wayOnLabel,
    required this.wayOn,
    this.onWayOn,
  });

  final Object? error;

  /// "Couldn't load this lesson."
  final String failed;
  final VoidCallback onRetry;

  /// "Go to your lessons", and its address.
  final String wayOnLabel;
  final String wayOn;

  /// What the button does in place of opening [wayOn]: closing a sheet, or
  /// going back to the page under this one.
  final VoidCallback? onWayOn;

  @override
  Widget build(BuildContext context) {
    final missing = switch (error) {
      ApiError(:final message) when refused(error) => message,
      _ => null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        HcTold(
          child: Text(
            missing ?? failed,
            textAlign: TextAlign.center,
            style: HiCoachText.bodyStrong.copyWith(color: context.colors.ink),
          ),
        ),
        const SizedBox(height: HiCoachShape.space16),
        OutlinedButton(
          onPressed: missing == null
              ? onRetry
              : onWayOn ?? () => context.go(wayOn),
          child: Text(missing == null ? 'Try again' : wayOnLabel),
        ),
      ],
    );
  }
}
