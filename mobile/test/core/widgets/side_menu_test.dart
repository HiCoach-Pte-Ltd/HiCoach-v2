import 'package:flutter/widgets.dart' show Row, ValueKey;
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';
import 'package:material_ui/material_ui.dart'
    show Material, MaterialApp, SizedBox;

void main() {
  const c = HiCoachColors.brand;

  Future<void> pumpMenu(
    WidgetTester t, {
    void Function()? onNewLesson,
    void Function()? onInvite,
  }) => t.pumpWidget(
    MaterialApp(
      theme: buildHiCoachTheme(),
      home: Row(
        children: [
          HcSideMenu(
            currentIndex: 0,
            onSelected: (_) {},
            onNewLesson: onNewLesson ?? () {},
            onInvite: onInvite ?? () {},
          ),
          const SizedBox.shrink(),
        ],
      ),
    ),
  );

  /// The surface a button draws itself on: its fill and its text colour.
  Material surface(WidgetTester t, String key) => t.widget<Material>(
    find
        .descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(Material),
        )
        .first,
  );

  testWidgets('Invite is a dark button with light text on the dark menu', (
    t,
  ) async {
    await pumpMenu(t);
    final invite = surface(t, 'side-menu-invite');
    expect(invite.color, c.ink2);
    expect(invite.textStyle?.color, c.paper);
  });

  testWidgets('New lesson is the Emerald button with Ink text', (t) async {
    await pumpMenu(t);
    final newLesson = surface(t, 'side-menu-new-lesson');
    expect(newLesson.color, c.emerald500);
    expect(newLesson.textStyle?.color, c.ink);
  });

  testWidgets(
    'the icon and word of each button sit in its middle, spaced alike',
    (t) async {
      await pumpMenu(t);
      final newLesson = t.getRect(
        find.byKey(const ValueKey('side-menu-new-lesson')),
      );
      final invite = t.getRect(find.byKey(const ValueKey('side-menu-invite')));
      final plus = t.getRect(
        find.byKey(const ValueKey('side-menu-new-lesson-icon')),
      );
      final person = t.getRect(find.byIcon(Symbols.person_add_rounded));
      final newWord = t.getRect(find.text('New lesson'));
      final inviteWord = t.getRect(find.text('Invite students'));

      // The plus takes only the width it draws (13.6 of its 24 units).
      expect(plus.width, closeTo(18 * 13.6 / 24, 0.01));
      // So the gap from icon to word is the same in both buttons.
      expect(
        newWord.left - plus.right,
        closeTo(inviteWord.left - person.right, 0.01),
      );
      // And each icon-and-word group is centred in its button.
      expect((plus.left + newWord.right) / 2, closeTo(newLesson.center.dx, 1));
      expect(
        (person.left + inviteWord.right) / 2,
        closeTo(invite.center.dx, 1),
      );
      expect(newLesson.center.dx, invite.center.dx);
    },
  );

  testWidgets('the two buttons are the same size and both work', (t) async {
    var lessons = 0;
    var invites = 0;
    await pumpMenu(t, onNewLesson: () => lessons++, onInvite: () => invites++);
    expect(
      t.getSize(find.byKey(const ValueKey('side-menu-invite'))),
      t.getSize(find.byKey(const ValueKey('side-menu-new-lesson'))),
    );
    await t.tap(find.text('New lesson'));
    await t.tap(find.text('Invite students'));
    expect(lessons, 1);
    expect(invites, 1);
  });
}
