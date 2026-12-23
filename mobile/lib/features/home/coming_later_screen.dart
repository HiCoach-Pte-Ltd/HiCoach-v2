import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/tab_bar.dart';

/// Stands in for a tab that a later update builds (Students), so every tab in
/// the bar goes somewhere. Also the stand-in for an
/// action whose journey is built later (a lesson link, inviting students):
/// pass [message] to say so in its own words. [tabIndex] is the tab to keep lit.
class ComingLaterScreen extends ConsumerWidget {
  const ComingLaterScreen({
    super.key,
    required this.tabIndex,
    this.name,
    this.message,
  }) : assert(name != null || message != null);

  final int tabIndex;
  final String? name;
  final String? message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: context.colors.paper2,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(HiCoachShape.margin),
            child: Text(
              message ?? '$name is coming in a later update.',
              textAlign: TextAlign.center,
              style: HiCoachText.bodyText.copyWith(color: context.colors.grey),
            ),
          ),
        ),
      ),
      bottomNavigationBar: HcTabBar(
        currentIndex: tabIndex,
        requestsWaiting: ref.watch(requestsWaitingProvider),
        unreadMessages: ref.watch(unreadMessagesProvider),
        onSelected: (i) => context.go(Routes.forTab(i)),
      ),
    );
  }
}
