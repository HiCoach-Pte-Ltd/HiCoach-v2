import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import '../../core/widgets/whole_text.dart';

/// "It rained near your next lesson" (docs/requirements.md, "Rain notice").
/// Every sentence is written by the backend.
class RainNotice {
  const RainNotice({
    required this.id,
    required this.title,
    required this.line,
    this.lessonId,
    this.ask,
  });

  final String id;

  /// "Rain near Farrer Park Tennis Centre in the last hour".
  final String title;

  /// "Before your 9:00 am lesson with Marcus Tan."
  final String line;

  /// Null for a group class.
  final String? lessonId;

  /// Null when there is no one student to ask.
  final RainAsk? ask;

  factory RainNotice.fromJson(Map<String, dynamic> json) {
    final ask = jsonOptMap(json, 'ask');
    return RainNotice(
      id: jsonString(json, 'id'),
      title: jsonString(json, 'title'),
      line: jsonString(json, 'line'),
      lessonId: jsonOptString(json, 'lesson_id'),
      ask: ask == null ? null : RainAsk.fromJson(ask),
    );
  }

  /// The notices in the answer of `GET /api/v1/coach/requests`; none from a
  /// server older than them.
  static List<RainNotice> listFromJson(Map<String, dynamic> json) => [
    for (final n in json['rain_notices'] as List? ?? const [])
      RainNotice.fromJson(n as Map<String, dynamic>),
  ];
}

/// The notices still to show, the soonest lesson first. They come with the
/// requests, which the app reads every minute while it is open.
final rainNoticesProvider = NotifierProvider<RainNotices, List<RainNotice>>(
  RainNotices.new,
);

class RainNotices extends Notifier<List<RainNotice>> {
  /// Closed here: an answer already on its way must not bring one back.
  final _closed = <String>{};

  @override
  List<RainNotice> build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return const [];
  }

  void set(List<RainNotice> notices) => state = [
    for (final n in notices)
      if (!_closed.contains(n.id)) n,
  ];

  /// Closes [notice] on every device. When the server can't be told, it stays
  /// closed on this one.
  Future<void> close(RainNotice notice) async {
    _closed.add(notice.id);
    set(state);
    try {
      await ref
          .read(apiClientProvider)
          .post('/api/v1/coach/rain_notices/${notice.id}/read', asks: true);
    } on ApiError {
      return;
    }
  }
}

/// Floats a rain notice over the top of [child], whatever screen that is,
/// until the coach closes it. One at a time.
class RainNoticeFrame extends ConsumerWidget {
  const RainNoticeFrame({super.key, required this.active, required this.child});

  /// Whether a signed-in screen is showing.
  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notice = active ? ref.watch(rainNoticesProvider).firstOrNull : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (notice != null)
          Align(
            alignment: Alignment.topRight,
            child: SafeArea(
              minimum: const EdgeInsets.all(HiCoachShape.space12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: _NoticeCard(
                  key: const ValueKey('rain-notice'),
                  notice: notice,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _NoticeCard extends ConsumerWidget {
  const _NoticeCard({super.key, required this.notice});

  final RainNotice notice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final notices = ref.read(rainNoticesProvider.notifier);
    final ask = notice.ask;
    final lessonId = notice.lessonId;

    return Material(
      color: c.paper,
      // Over any screen: the shadow lifts it off a light one.
      elevation: 6,
      shadowColor: c.ink,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        side: BorderSide(color: c.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space16,
          HiCoachShape.space8,
          HiCoachShape.space8,
          HiCoachShape.space16,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: HiCoachShape.space8),
              child: Icon(Symbols.rainy_rounded, color: c.emerald700),
            ),
            const SizedBox(width: HiCoachShape.space12),
            Expanded(
              // Taller than the screen with very large text, it scrolls; the
              // way to close it stays in sight.
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.only(top: HiCoachShape.space8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MergeSemantics(
                      child: Semantics(
                        liveRegion: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              notice.title,
                              style: HiCoachText.labelStrong.copyWith(
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: HiCoachShape.space4),
                            Text(
                              notice.line,
                              style: HiCoachText.label.copyWith(color: c.grey),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (ask != null && lessonId != null) ...[
                      const SizedBox(height: HiCoachShape.space12),
                      FilledButton(
                        onPressed: () {
                          unawaited(notices.close(notice));
                          unawaited(
                            ref
                                .read(routerProvider)
                                .push(
                                  Routes.chatFromLesson(lessonId),
                                  extra: ask.message,
                                ),
                          );
                        },
                        child: HcWholeWords(ask.label),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // No tooltip: this is above the app's overlay.
            IconButton(
              onPressed: () => notices.close(notice),
              icon: Icon(
                Symbols.close_rounded,
                color: c.grey,
                semanticLabel: 'Close the rain notice',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
