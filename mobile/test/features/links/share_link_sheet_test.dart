import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/features/links/link_models.dart';
import 'package:hi_coach/features/links/share_link_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../students/students_screen_test.dart' show loadAppFonts;

const _share = LinkShare(
  url: 'https://hicoach.app/l/K7QM4-XP2RD',
  shown: 'hicoach.app/l/K7QM4-XP2RD',
  code: 'K7QM4-XP2RD',
  heading: "Chloe's serve with Daniel Reyes",
  message: 'See it here: hicoach.app/l/K7QM4-XP2RD',
);

void main() {
  Future<List<Rect>> targets(WidgetTester t, Size size, double text) async {
    await t.runAsync(loadAppFonts);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildHiCoachTheme(),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(text),
            ),
            child: const Scaffold(body: ShareLinkSheet(share: _share)),
          ),
        ),
      ),
    );
    return [
      for (final name in ['WhatsApp', 'Messages', 'Mail', 'More'])
        t.getRect(find.text(name)),
    ];
  }

  testWidgets('four across at normal text', (t) async {
    final all = await targets(t, const Size(390, 844), 1);
    expect({for (final r in all) r.top}, hasLength(1));
  });

  testWidgets('two by two at 320 px and 2x text, all in one size', (t) async {
    final [whatsapp, messages, mail, more] = await targets(
      t,
      const Size(320, 640),
      2,
    );
    expect(whatsapp.top, messages.top);
    expect(mail.top, greaterThan(whatsapp.bottom));
    expect(mail.top, more.top);
    expect(messages.left - whatsapp.right, greaterThan(8));
    expect({
      for (final r in [whatsapp, messages, mail, more]) r.height.round(),
    }, hasLength(1));
  });
}
