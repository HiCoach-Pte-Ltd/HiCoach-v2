import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import 'setup_scaffold.dart';

/// Step 3, the photo and showcase video. Picking and sending the files comes
/// in the next update; until then the step says so and can be skipped.
class PhotoStepScreen extends StatelessWidget {
  const PhotoStepScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SetupStepScaffold(
      stepNumber: 3,
      title: 'Photo and showcase video',
      line: 'What students see first.',
      action: OutlinedButton(
        onPressed: () => leaveSetupStep(context),
        child: const Text('Back to set-up'),
      ),
      children: [
        Text(
          'Adding your photo and a video of up to 60 seconds comes in the '
          'next update. Skip this step for now.',
          style: HiCoachText.bodyText.copyWith(color: c.ink),
        ),
      ],
    );
  }
}
