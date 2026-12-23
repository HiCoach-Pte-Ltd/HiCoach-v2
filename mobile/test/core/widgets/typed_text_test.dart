import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/hc_text_field.dart';
import 'package:hi_coach/core/widgets/page_band.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';
import 'package:hi_coach/features/lesson/series_scope_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sides_test.dart' show sidesApp;

/// Nothing typed is lost without a question (docs/requirements.md, "Leaving a
/// page or sheet of the app with something typed").
void main() {
  final question = find.text('Leave without saving?');

  Future<void> phoneBack(WidgetTester t) async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  }

  Future<void> answer(WidgetTester t, String words) async {
    expect(question, findsOneWidget);
    await t.tap(find.text(words));
    await t.pumpAndSettle();
    expect(question, findsNothing);
  }

  group('a page', () {
    final box = TextEditingController();
    late StateSetter change;
    var enabled = true;
    String? saved;
    var search = false;

    /// A long page with one box, opened over a parent.
    Future<void> open(WidgetTester t) async {
      box.text = 'As it was';
      enabled = true;
      saved = null;
      search = false;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => Scaffold(
                    body: StatefulBuilder(
                      builder: (context, set) {
                        change = set;
                        return ListView(
                          children: [
                            HcPageBand(
                              title: 'Page',
                              onBack: () => Navigator.of(context).pop(),
                            ),
                            HcTextField(
                              label: 'Box',
                              controller: box,
                              enabled: enabled,
                              saved: saved,
                              search: search,
                            ),
                            for (var i = 0; i < 40; i++)
                              const SizedBox(height: 200),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
    }

    testWidgets('with nothing typed it closes at once', (t) async {
      await open(t);
      await phoneBack(t);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets("with something typed the phone's Back and the arrow ask, and "
        'Keep writing keeps it', (t) async {
      await open(t);
      await t.enterText(find.byType(TextField), 'New words');
      await t.pump();
      await phoneBack(t);
      await answer(t, 'Keep writing');
      expect(find.text('New words'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await answer(t, 'Leave');
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('typed and put back as it was: nothing to ask', (t) async {
      await open(t);
      await t.enterText(find.byType(TextField), 'New words');
      await t.enterText(find.byType(TextField), 'As it was');
      await t.pump();
      await phoneBack(t);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('words the screen puts in itself are nobody\'s typing', (
      t,
    ) async {
      await open(t);
      box.text = 'From HiCoach';
      await t.pump();
      await phoneBack(t);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('it asks too once the box has scrolled away', (t) async {
      await open(t);
      await t.enterText(find.byType(TextField), 'New words');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      await t.drag(find.byType(ListView), const Offset(0, -4000));
      await t.pumpAndSettle();
      await phoneBack(t);
      await answer(t, 'Keep writing');
    });

    testWidgets('sent, saved and searched words are not asked about', (
      t,
    ) async {
      for (final set in [
        () => enabled = false,
        () => saved = 'New words',
        () => search = true,
      ]) {
        await open(t);
        await t.enterText(find.byType(TextField), 'New words');
        change(set);
        await t.pumpAndSettle();
        await phoneBack(t);
        expect(question, findsNothing);
        expect(find.text('Open'), findsOneWidget);
      }
    });
  });

  testWidgets('a sheet asks however it is closed by hand', (t) async {
    final box = TextEditingController();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showLessonSheet<void>(
              context,
              (_) => SizedBox(
                height: 300,
                child: Column(
                  children: [
                    const SheetGrabber(),
                    HcTextField(label: 'Why', controller: box),
                  ],
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    Future<void> drag() async {
      await t.fling(find.byType(SheetGrabber), const Offset(0, 250), 2000);
      await t.pumpAndSettle();
    }

    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await drag();
    expect(find.byType(TextField), findsNothing);

    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'It rained');
    await t.pump();
    await drag();
    await answer(t, 'Keep writing');
    await t.tapAt(const Offset(200, 20));
    await t.pumpAndSettle();
    await answer(t, 'Keep writing');
    await phoneBack(t);
    expect(find.text('It rained'), findsOneWidget);
    await answer(t, 'Leave');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('New lesson, which has no page under it, asks once', (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = sidesApp(['coach']);
    await app.pump(t);
    final router = app.container.read(routerProvider);
    await t.tap(find.text('New lesson').first);
    await t.pumpAndSettle();
    final box = find.byType(HcTextField).last;
    await t.enterText(
      find.descendant(of: box, matching: find.byType(TextField)),
      '85',
    );
    await t.pump();
    await phoneBack(t);
    await answer(t, 'Leave');
    expect(router.state.uri.path, Routes.home);
  });

  testWidgets('the menu beside a page on a computer asks too', (t) async {
    t.view.physicalSize = const Size(1280, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = sidesApp(['coach']);
    await app.pump(t);
    final router = app.container.read(routerProvider);
    router.go(Routes.lessonLinkFrom(0));
    await t.pumpAndSettle();
    final box = find.byType(HcTextField).last;
    await t.enterText(
      find.descendant(of: box, matching: find.byType(TextField)),
      '85',
    );
    await t.pump();
    final settings = find.descendant(
      of: find.byType(HcSideMenu),
      matching: find.text('Profile and settings'),
    );
    await t.tap(settings);
    await t.pumpAndSettle();
    // Tapped again beside the question: still one question.
    await t.tap(settings);
    await t.pumpAndSettle();
    await answer(t, 'Keep writing');
    expect(router.state.uri.path, Routes.lessonLink);
    expect(find.text('85'), findsOneWidget);
    await t.tap(settings);
    await t.pumpAndSettle();
    await answer(t, 'Leave');
    expect(router.state.uri.path, Routes.settings);
  });
}
