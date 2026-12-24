import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/features/chat/chat_models.dart';
import 'package:hi_coach/features/chat/chat_parts.dart';
import 'package:material_ui/material_ui.dart';

ChatMessage _message(int i) => ChatMessage(
  id: 'm$i',
  text: 'Message $i',
  sender: ChatSender.student,
  mine: false,
  from: null,
  time: '8:45 am',
  day: 'Today',
  seen: false,
  card: null,
);

void main() {
  // What stands at the bottom of a chat moves to the end of the list when the
  // room gets small (the keyboard, a phone on its side) and back again.
  testWidgets('the messages keep their places and selected words as the foot '
      'comes to the end of the list and goes', (t) async {
    Future<void> show({Widget? end}) => t.pumpWidget(
      MaterialApp(
        theme: buildHiCoachTheme(),
        home: Scaffold(
          body: ChatMessageList(
            other: 'Lisa',
            messages: [for (var i = 1; i <= 40; i++) _message(i)],
            hasEarlier: false,
            loadingEarlier: false,
            onEarlier: () {},
            emptyLine: '',
            card: (_, _) => const SizedBox(),
            end: end,
          ),
        ),
      ),
    );
    await show();
    final words = find.text('Message 38');
    await t.longPress(words);
    await t.pumpAndSettle();
    bool selected() => t
        .renderObject<RenderParagraph>(
          find.descendant(of: words, matching: find.byType(RichText)),
        )
        .selections
        .isNotEmpty;
    expect(selected(), isTrue);
    final newest = t.getBottomLeft(find.text('Message 40')).dy;

    await show(end: const SizedBox(height: 90, child: Text('The foot')));
    await t.pumpAndSettle();
    expect(find.text('The foot'), findsOneWidget);
    expect(t.getBottomLeft(find.text('Message 40')).dy, newest - 90);
    expect(selected(), isTrue);

    await show();
    await t.pumpAndSettle();
    expect(t.getBottomLeft(find.text('Message 40')).dy, newest);
    expect(selected(), isTrue);
  });
}
