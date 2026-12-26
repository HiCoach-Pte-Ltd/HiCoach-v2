import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/format/sg_format.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/booking_coach.dart';
import 'package:hi_coach/features/student_side/find_coach_models.dart';
import 'package:hi_coach/features/student_side/student_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../lesson/lesson_support.dart' show deepCopy;
import '../students/students_screen_test.dart' show loadAppFonts;
import '../../support/find_words.dart';

// Find a coach in the app (slice 11, piece 8), on the API's example answer
// (docs/api/examples/student_explore.json): the filters send what was picked,
// the cards and every word are the API's, the heart shows the API's answer,
// and the area picked is kept on the phone. Home's "Find a coach" shows only
// when the API sends it.

const _explore = '/api/v1/student/explore';
const _home = '/api/v1/student/home';
const _booking = '/api/v1/student/coaches/daniel-reyes/booking';
const _adaHeart = '/api/v1/student/coaches/ada-low/favourite';

Map<String, dynamic> _example(String name) =>
    deepCopy(readExample('student_$name')) as Map<String, dynamic>;

/// A third coach, the login's own card: no heart.
Map<String, dynamic> get _ownCard => {
  ...(_example('explore')['coaches'] as List).last as Map<String, dynamic>,
  'slug': 'mei-tan',
  'name': 'Mei Tan',
  'favourite': null,
  'heart_label': null,
};

/// The explore answer for what [o] asked: its sport, tags and area as the
/// server reads them, and on page 2 the last coach.
Map<String, dynamic> _answer(RequestOptions o) {
  final q = o.queryParameters;
  final sport = q['sport'] as String?;
  final picked = (q['tags[]'] as List?)?.cast<String>() ?? const <String>[];
  final page = _example('explore');
  final tags = sport == null
      ? <Object?>[]
      : [
          for (final tag in page['tags'] as List)
            {
              ...tag as Map<String, dynamic>,
              'picked': picked.contains(tag['key']),
            },
        ];
  final listed = [for (final a in page['areas'] as List) (a as Map)['key']];
  final base = {
    ...page,
    'sport': sport,
    'tags': tags,
    'area': listed.contains(q['area']) ? q['area'] : null,
  };
  if (q['page'] == '2') {
    return {
      ...base,
      'favourites': <Object?>[],
      'coaches': [_ownCard],
      'classes': <Object?>[],
      'page': 2,
      'next_page': null,
    };
  }
  return base;
}

/// Lisa's phone. [reply] answers first; the examples the rest.
TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  TokenStore? lastArea,
  Sharing? sharing,
  List<Uri>? browser,
}) => TestApp(
  token: 'tok',
  lastArea: lastArea,
  overrides: [
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
    if (browser != null) openInBrowserProvider.overrideWithValue(browser.add),
  ],
  reply: (o) =>
      reply?.call(o) ??
      switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        (_, _home) => jsonReply(200, _example('home')),
        ('GET', _explore) => jsonReply(200, _answer(o)),
        ('GET', _booking) => jsonReply(200, _example('booking')),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

GoRouter _router(TestApp app) => app.container.read(routerProvider);

String _path(TestApp app) => _router(app).state.uri.path;

Future<void> _open(WidgetTester t, TestApp app, [String? at]) async {
  unawaited(_router(app).push(at ?? Routes.studentFind));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// What the last explore request asked for.
Map<String, dynamic> _asked(TestApp app) =>
    app.requestsTo('GET', _explore).last.queryParameters;

Finder _sport(String? key) => find.byKey(ValueKey('sport-$key'));
Finder _tag(String key) => find.byKey(ValueKey('tag-$key'));

Future<void> _pickArea(WidgetTester t, String name) async {
  await _tap(t, find.byType(DropdownButtonFormField<String?>));
  await t.tap(find.text(name).last);
  await t.pumpAndSettle();
}

/// The heart of coach [slug] on the Coaches list.
Finder _heart(String slug) => find.byKey(ValueKey('heart-$slug'));

bool _filled(WidgetTester t, Finder heart) =>
    t
        .widget<Icon>(find.descendant(of: heart, matching: find.byType(Icon)))
        .fill ==
    1;

void main() {
  // Student app audit (004), finding 2: at 200% the box read "Anywhere in",
  // the rest of the name cut off under it.
  testWidgets('at 200% text the area picked shows whole in its box', (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.runAsync(loadAppFonts);
    final app = _app();
    await app.pump(t);
    await _open(t, app);

    final box = find.byType(DropdownButtonFormField<String?>);
    final name = find.descendant(
      of: box,
      matching: find.text('Anywhere in Singapore'),
    );
    // On a phone the box stays one line tall, so a second line is hidden.
    final paragraph = t.renderObject<RenderParagraph>(name.first);
    final lines = paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 21),
        )
        .map((b) => b.top)
        .toSet();
    expect(lines, hasLength(1), reason: 'the name wraps onto a second line');
    final field = t.getRect(box);
    final text = t.getRect(name.first);
    expect(
      field.contains(text.topLeft) && field.contains(text.bottomRight),
      isTrue,
      reason: 'name at $text, box at $field',
    );
  });

  test('the example parses, and the own card has no heart', () {
    final page = FindCoachPage.fromJson(_example('explore'));
    expect(page.favourites.single.heart, (
      on: true,
      label: 'Remove Daniel Reyes from your favourites',
    ));
    expect(page.coaches.last.heart?.label, 'Add Ada Low to your favourites');
    expect(page.areas.first, (key: null, name: 'Anywhere in Singapore'));
    expect(page.nextPage, 2);
    expect(CoachCard.fromJson(_ownCard).heart, isNull);
    expect(StudentHome.fromJson(_example('home')).findCoach, isNull);
  });

  // Slice 11, piece 9.
  testPhone('Group classes on the switch: the rows, each opening the '
      'class, and the filters kept', (t) async {
    final app = _app();
    await app.pump(t);
    await _open(t, app);
    final classes = find.descendant(
      of: find.byKey(const ValueKey('find-coach-switch')),
      matching: find.text('Group classes'),
    );
    expect(find.text("Beginners' clinic"), findsNothing);

    await _tap(t, classes);
    expect(
      find.text('Ada Low'),
      findsNothing,
      reason: 'the coaches are switched off',
    );
    for (final line in [
      "Beginners' clinic",
      'Wed 16 Dec, 8:00 am · 1 h',
      'With Daniel Reyes',
      'Kallang Tennis Centre',
      'About 6 km from Tampines',
      '2 of 4 places left',
      r'Each student pays S$90 with 2 in the class, S$75 with 3 or S$82.50 '
          'with 4.',
      'What you need first: Can hit 10 rallies in a row',
    ]) {
      expect(find.words(line), findsOneWidget, reason: line);
    }
    // A screen reader hears the row as one button.
    final semantics = t.ensureSemantics();
    await t.pumpAndSettle();
    expect(
      t.getSemantics(find.text("Beginners' clinic")),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
    await _tap(t, find.text("Beginners' clinic"));
    expect(_path(app), Routes.studentClassLink('K7QM4XP2RD'));
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(_path(app), Routes.studentFind);

    await _tap(t, _sport('tennis'));
    expect(_asked(app)['sport'], 'tennis');
    expect(
      find.text("Beginners' clinic"),
      findsOneWidget,
      reason: 'still on classes',
    );

    await _tap(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('find-coach-switch')),
        matching: find.text('Coaches'),
      ),
    );
    expect(find.text('Ada Low'), findsOneWidget);
  });

  testPhone('with no class, the line for none; from a server without '
      'classes, no switch', (t) async {
    var old = false;
    final app = _app(
      reply: (o) => o.path != _explore
          ? null
          : jsonReply(200, {
              for (final MapEntry(:key, :value) in _answer(o).entries)
                if (!old || !key.startsWith('classes')) key: value,
              if (!old) 'classes': <Object?>[],
            }),
    );
    await app.pump(t);
    await _open(t, app);
    await _tap(t, find.text('Group classes'));
    expect(find.text('None to join yet.'), findsOneWidget);

    old = true;
    await _tap(t, _sport('tennis'));
    expect(find.byKey(const ValueKey('find-coach-switch')), findsNothing);
    expect(find.text('Ada Low'), findsOneWidget);
  });

  testPhone('waits, says when it failed, and tries again', (t) async {
    var fail = true;
    final gate = Completer<void>();
    final app = _app(
      reply: (o) =>
          o.path == _explore && fail ? errorReply(500, 'server_error') : null,
    );
    await app.pump(t);
    app.adapter.hold = gate.future;
    unawaited(_router(app).push(Routes.studentFind));
    await t.pump();
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(find.text("Couldn't load the coaches."), findsOneWidget);

    fail = false;
    await _tap(t, find.text('Try again'));
    expect(find.text('Find a coach'), findsOneWidget);
    expect(find.text('Ada Low'), findsOneWidget);
  });

  testPhone('shows the API\'s words and cards, favourites first', (t) async {
    final app = _app();
    await app.pump(t);
    await _open(t, app);
    for (final words in [
      'Find a coach',
      'Pick a sport and your area. Open a coach to see their free times and '
          'book a lesson.',
      'Sport',
      'Your area',
      'The coaches nearest your area come first.',
      'Your favourites',
      'Coaches',
      'Show more coaches',
      'Tennis, S\$70 an hour',
      'No reviews yet',
      'About 4 km from Tampines',
    ]) {
      expect(find.text(words), findsWidgets, reason: words);
    }
    // No sport asked for: no tags.
    expect(find.text('Tags'), findsNothing);
    expect(
      t.getTopLeft(find.text('Your favourites')).dy,
      // The list's heading, under the switch's "Coaches".
      lessThan(t.getTopLeft(find.text('Coaches').last).dy),
    );
    expect(t.takeException(), isNull);
  });

  testPhone('each filter picked is sent, and a new sport drops the tags', (
    t,
  ) async {
    final app = _app();
    await app.pump(t);
    await _open(t, app);
    expect(_asked(app), isEmpty);

    await _tap(t, _sport('pickleball'));
    expect(_asked(app), {'sport': 'pickleball'});
    expect(find.text('Tags'), findsOneWidget);
    expect(find.text('Coaches with every tag you tick.'), findsOneWidget);

    await _tap(t, _tag('kid_friendly'));
    expect(_asked(app), {
      'sport': 'pickleball',
      'tags[]': ['kid_friendly'],
    });
    await _tap(t, _tag('court_provided'));
    expect(_asked(app), {
      'sport': 'pickleball',
      'tags[]': ['kid_friendly', 'court_provided'],
    });
    await _tap(t, _tag('kid_friendly'));
    expect(_asked(app), {
      'sport': 'pickleball',
      'tags[]': ['court_provided'],
    });

    await _pickArea(t, 'Ang Mo Kio');
    expect(_asked(app), {
      'sport': 'pickleball',
      'tags[]': ['court_provided'],
      'area': 'ang-mo-kio',
    });

    await _tap(t, _sport('tennis'));
    expect(_asked(app), {'sport': 'tennis', 'area': 'ang-mo-kio'});

    await _tap(t, _sport(null));
    expect(_asked(app), {'area': 'ang-mo-kio'});
    expect(find.text('Tags'), findsNothing);

    await _pickArea(t, 'Anywhere in Singapore');
    expect(_asked(app), isEmpty);
  });

  testPhone('with none to show, the API\'s line, and Clear the tags', (
    t,
  ) async {
    const line = 'No coaches match. Try fewer tags.';
    final app = _app(
      reply: (o) => o.path == _explore
          ? jsonReply(200, {
              ..._answer(o),
              'favourites': <Object?>[],
              'coaches': <Object?>[],
              'next_page': null,
              'empty': {
                'line': line,
                'clear_tags_label': o.queryParameters['tags[]'] == null
                    ? null
                    : 'Clear the tags',
              },
            })
          : null,
    );
    await app.pump(t);
    await _open(t, app, '${Routes.studentFind}?sport=tennis&tags=kid_friendly');
    expect(_asked(app), {
      'sport': 'tennis',
      'tags[]': ['kid_friendly'],
    });
    expect(find.text(line), findsOneWidget);
    expect(find.text('Your favourites'), findsNothing);
    expect(find.text('Show more coaches'), findsNothing);

    await _tap(t, find.text('Clear the tags'));
    expect(_asked(app), {'sport': 'tennis'});
    expect(find.text(line), findsOneWidget);
    expect(find.text('Clear the tags'), findsNothing);
  });

  testPhone('Show more coaches asks for the next page with the filters, '
      'and goes once there is none', (t) async {
    final app = _app();
    await app.pump(t);
    await _open(
      t,
      app,
      '${Routes.studentFind}?sport=tennis&tags=kid_friendly&area=tampines',
    );
    expect(find.text('Mei Tan'), findsNothing);

    await _tap(t, find.text('Show more coaches'));
    expect(_asked(app), {
      'sport': 'tennis',
      'tags[]': ['kid_friendly'],
      'area': 'tampines',
      'page': '2',
    });
    expect(find.text('Mei Tan'), findsOneWidget);
    // The first page's cards stay above it.
    expect(find.text('Ada Low'), findsOneWidget);
    expect(find.text('Show more coaches'), findsNothing);
    // The favourites and the classes came with the first page only.
    expect(find.text('Your favourites'), findsOneWidget);
    await _tap(t, find.text('Group classes'));
    expect(find.text("Beginners' clinic"), findsOneWidget);
  });

  testPhone('Show more coaches that fails says why, and can be pressed '
      'again', (t) async {
    var fail = true;
    final app = _app(
      reply: (o) => fail && o.queryParameters['page'] == '2'
          ? errorReply(500, 'server_error')
          : null,
    );
    await app.pump(t);
    await _open(t, app);
    await _tap(t, find.text('Show more coaches'));
    expect(find.text('test message for server_error'), findsOneWidget);
    expect(find.text('Ada Low'), findsOneWidget);

    fail = false;
    await _tap(t, find.text('Show more coaches'));
    expect(find.text('Mei Tan'), findsOneWidget);
  });

  testPhone('a coach of two sports shows both prices, and one whose ID alone '
      'was checked says only that', (t) async {
    final app = _app(
      reply: (o) => o.path == _explore
          ? jsonReply(200, {
              ..._answer(o),
              'favourites': <Object?>[],
              'coaches': [
                {
                  ..._ownCard,
                  'badge': {
                    'label': 'ID checked',
                    'spoken': 'ID checked',
                    'seal': false,
                  },
                  'sport_lines': [
                    r'Tennis, S$70 an hour',
                    r'Pickleball, S$55 an hour',
                  ],
                },
              ],
            })
          : null,
    );
    await app.pump(t);
    await _open(t, app);
    expect(find.text(r'Tennis, S$70 an hour'), findsOneWidget);
    expect(find.text(r'Pickleball, S$55 an hour'), findsOneWidget);
    expect(find.text('ID checked'), findsOneWidget);
    expect(find.text('Verified Coach'), findsNothing);
  });

  testPhone('a second filter picked before the first one answers is sent with '
      'it', (t) async {
    final app = _app();
    await app.pump(t);
    await _open(t, app, '${Routes.studentFind}?sport=tennis');
    final answer = slow(app);
    await t.tap(_tag('kid_friendly'));
    await t.pump();
    await t.tap(_tag('court_provided'));
    await t.pump();
    answer();
    await t.pumpAndSettle();
    expect(_asked(app), {
      'sport': 'tennis',
      'tags[]': ['kid_friendly', 'court_provided'],
    });
  });

  testPhone('pulled down, it reads the coaches again', (t) async {
    var later = false;
    final app = _app(
      reply: (o) => later && o.path == _explore
          ? jsonReply(200, {
              ..._answer(o),
              'coaches': [_ownCard],
              'next_page': null,
            })
          : null,
    );
    await app.pump(t);
    await _open(t, app);
    later = true;
    await t.fling(find.text('Your area'), const Offset(0, 1200), 1500);
    await t.pumpAndSettle();
    expect(find.text('Mei Tan'), findsOneWidget);
    expect(find.text('Ada Low'), findsNothing);
  });

  testPhone("a coach who isn't there leads to Find a coach", (t) async {
    final app = _app();
    await app.pump(t);
    await _open(t, app, Routes.studentBook('nobody-here'));
    expect(find.text('test message for not_found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await _tap(t, find.widgetWithText(OutlinedButton, 'Find a coach'));
    expect(_path(app), Routes.studentFind);
    await _tap(t, find.byTooltip('Back'));
    expect(_path(app), Routes.studentHome);
  });

  testPhone('a card opens the coach\'s booking screen', (t) async {
    final app = _app();
    await app.pump(t);
    await _open(t, app);
    await _tap(t, find.text('Daniel Reyes').last);
    expect(_path(app), Routes.studentBook('daniel-reyes'));
    expect(find.text('Book Daniel Reyes'), findsOneWidget);
    await _tap(t, find.byTooltip('Back'));
    expect(_path(app), Routes.studentFind);
  });

  testPhone('the heart sends PUT, then DELETE, and shows what the API '
      'answers', (t) async {
    final semantics = t.ensureSemantics();
    final app = _app(
      reply: (o) => switch ((o.method, o.path)) {
        ('PUT', _adaHeart) => jsonReply(200, {
          'favourite': true,
          'heart_label': 'Ada Low is kept. Take her out',
        }),
        ('DELETE', _adaHeart) => jsonReply(200, {
          'favourite': false,
          'heart_label': 'Keep Ada Low again',
        }),
        _ => null,
      },
    );
    await app.pump(t);
    await _open(t, app);
    expect(_filled(t, _heart('ada-low')), isFalse);
    // A screen reader hears the API's name for it.
    expect(
      t.getSemantics(_heart('ada-low')),
      isSemantics(isButton: true, tooltip: 'Add Ada Low to your favourites'),
    );

    await _tap(t, find.byTooltip('Add Ada Low to your favourites'));
    expect(app.requestsTo('PUT', _adaHeart), hasLength(1));
    expect(find.byTooltip('Ada Low is kept. Take her out'), findsOneWidget);
    expect(
      t.getSemantics(_heart('ada-low')),
      isSemantics(isButton: true, tooltip: 'Ada Low is kept. Take her out'),
    );
    expect(_filled(t, _heart('ada-low')), isTrue);

    await _tap(t, find.byTooltip('Ada Low is kept. Take her out'));
    expect(app.requestsTo('DELETE', _adaHeart), hasLength(1));
    expect(find.byTooltip('Keep Ada Low again'), findsOneWidget);
    expect(_filled(t, _heart('ada-low')), isFalse);
    semantics.dispose();
  });

  testPhone('a heart tapped twice quickly is sent once', (t) async {
    final app = _app(
      reply: (o) => o.method == 'PUT' && o.path == _adaHeart
          ? jsonReply(200, {'favourite': true, 'heart_label': 'Remove Ada Low'})
          : null,
    );
    await app.pump(t);
    await _open(t, app);
    final answer = slow(app);
    await t.tap(_heart('ada-low'));
    await t.pump();
    await t.tap(_heart('ada-low'));
    await t.pump();
    answer();
    await t.pumpAndSettle();
    expect(app.requestsTo('PUT', _adaHeart), hasLength(1));
    expect(_filled(t, _heart('ada-low')), isTrue);
  });

  testPhone('a heart the API refuses stays as it was, with its reason', (
    t,
  ) async {
    final app = _app(
      reply: (o) => o.method == 'PUT' && o.path == _adaHeart
          ? errorReply(404, 'not_found')
          : null,
    );
    await app.pump(t);
    await _open(t, app);
    await _tap(t, find.byTooltip('Add Ada Low to your favourites'));
    expect(find.text('test message for not_found'), findsOneWidget);
    expect(find.byTooltip('Add Ada Low to your favourites'), findsOneWidget);
    expect(_filled(t, _heart('ada-low')), isFalse);
  });

  /// Ada's heart as the list brings it.
  ResponseBody adaRead(RequestOptions o, {required bool on}) {
    final heart = {'favourite': on, 'heart_label': 'As read'};
    final json = _answer(o);
    for (final card in json['coaches'] as List) {
      if ((card as Map)['slug'] == 'ada-low') card.addAll(heart);
    }
    return jsonReply(200, json);
  }

  TestApp heartApp(bool Function() on) => _app(
    reply: (o) => switch ((o.method, o.path)) {
      ('PUT', _adaHeart) => jsonReply(200, {
        'favourite': true,
        'heart_label': 'Kept',
      }),
      ('GET', _explore) => adaRead(o, on: on()),
      _ => null,
    },
  );

  testPhone('a coach taken out elsewhere: pulled down, the heart is empty', (
    t,
  ) async {
    var kept = false;
    final app = heartApp(() => kept);
    await app.pump(t);
    await _open(t, app);
    await _tap(t, _heart('ada-low'));
    kept = true;
    expect(_filled(t, _heart('ada-low')), isTrue);

    kept = false;
    await t.fling(find.text('Your area'), const Offset(0, 1200), 1500);
    await t.pumpAndSettle();
    expect(_filled(t, _heart('ada-low')), isFalse);
  });

  testPhone('a heart pressed while the coaches are read isn\'t undone by '
      'them', (t) async {
    for (final heartFirst in [true, false]) {
      final app = heartApp(() => false);
      await app.pump(t);
      await _open(t, app);
      final read = slow(app);
      await t.fling(find.text('Your area'), const Offset(0, 1200), 1500);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(app.requestsTo('GET', _explore), hasLength(2));
      if (heartFirst) app.adapter.hold = null;
      await t.tap(_heart('ada-low'));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100));
      expect(app.requestsTo('PUT', _adaHeart), hasLength(1));
      read();
      await t.pumpAndSettle();
      expect(_filled(t, _heart('ada-low')), isTrue, reason: '$heartFirst');
      await t.pumpWidget(const SizedBox());
    }
  });

  testPhone('the login\'s own card has no heart', (t) async {
    final app = _app();
    await app.pump(t);
    await _open(t, app);
    await _tap(t, find.text('Show more coaches'));
    expect(find.text('Mei Tan'), findsOneWidget);
    expect(_heart('mei-tan'), findsNothing);
    expect(_heart('ada-low'), findsOneWidget);
  });

  testPhone('the area picked is kept on the phone and sent next time; a '
      'link\'s own filters win', (t) async {
    final kept = InMemoryTokenStore();
    final app = _app(lastArea: kept);
    await app.pump(t);
    await _open(t, app);
    await _pickArea(t, 'Ang Mo Kio');
    expect(await kept.read(), 'ang-mo-kio');

    await _tap(t, find.byTooltip('Back'));
    await _open(t, app);
    expect(_asked(app), {'area': 'ang-mo-kio'});
    expect(find.text('Ang Mo Kio'), findsOneWidget);

    await _tap(t, find.byTooltip('Back'));
    await _open(t, app, '${Routes.studentFind}?sport=tennis');
    expect(_asked(app), {'sport': 'tennis'});

    await _pickArea(t, 'Tampines');
    expect(await kept.read(), 'tampines');
    await _pickArea(t, 'Anywhere in Singapore');
    expect(await kept.read(), isNull);
  });

  testPhone('a kept area the phone can\'t read back shows the coaches '
      'anywhere', (t) async {
    final app = _app(lastArea: RecordingTokenStore(failReads: true));
    await app.pump(t);
    _router(app).go(Routes.studentFind);
    // Not settled: the wait's spinner would never let it.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Ada Low'), findsOneWidget);
    expect(_asked(app), isEmpty);
  });

  testPhone('screen readers hear each card by the coach\'s name, and the '
      'heart by the API\'s name; every target is 44 or more', (t) async {
    final semantics = t.ensureSemantics();
    final app = _app();
    await app.pump(t);
    await _open(t, app, '${Routes.studentFind}?sport=tennis');
    // The whole card in one, its name first.
    final card = find.bySemanticsLabel(
      RegExp(r'^Ada Low\nNo reviews yet\nTennis, S\$70 an hour\nKid-friendly$'),
    );
    expect(card, findsOneWidget);
    expect(t.getSemantics(card), isSemantics(isButton: true));
    expect(
      find.bySemanticsLabel(RegExp(r'^Daniel Reyes\nVerified coach\n')),
      findsNWidgets(2),
    );
    expect(
      t.getSemantics(_sport('tennis')),
      isSemantics(
        isButton: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    expect(
      t.getSemantics(_tag('kid_friendly')),
      isSemantics(hasCheckedState: true, isChecked: false),
    );

    for (final f in [
      _heart('ada-low'),
      _sport(null),
      _sport('tennis'),
      _tag('kid_friendly'),
      find.byType(DropdownButtonFormField<String?>),
      find.widgetWithText(OutlinedButton, 'Show more coaches'),
      find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'Back'),
    ]) {
      expect(t.getSize(f).height, greaterThanOrEqualTo(44), reason: '$f');
    }
    expect(t.getSize(_heart('ada-low')), const Size(48, 48));
    semantics.dispose();
  });

  testPhone('a hicoach.app/explore link opened while Find a coach shows asks '
      'with the new link\'s filters', (t) async {
    final app = _app();
    await app.pump(t);
    _router(app).go('${Routes.studentFind}?sport=tennis');
    await t.pumpAndSettle();
    expect(_asked(app)['sport'], 'tennis');

    _router(app).go('${Routes.studentFind}?sport=pickleball&area=tampines');
    await t.pumpAndSettle();
    expect(_asked(app)['sport'], 'pickleball');
    expect(_asked(app)['area'], 'tampines');

    // Every tag of the link is asked for, also one tag in place of another.
    for (final tag in ['balls_provided', 'group_lessons']) {
      _router(app)
          .go('${Routes.studentFind}?sport=tennis&tags=kid_friendly&tags=$tag');
      await t.pumpAndSettle();
      expect(_asked(app)['tags[]'], ['kid_friendly', tag]);
    }

    // An area HiCoach doesn't list reads as anywhere.
    _router(app).go('${Routes.studentFind}?area=johor');
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Anywhere in Singapore'), findsOneWidget);
    expect(find.text('Ada Low'), findsOneWidget);
  });

  testWidgets('at twice the text size on a 390 by 844 phone nothing '
      'overflows', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = _app();
    await app.pump(t);
    await _open(t, app, '${Routes.studentFind}?sport=tennis&area=tampines');
    expect(t.takeException(), isNull);
    await _tap(t, find.text('Show more coaches'));
    expect(t.takeException(), isNull);
    await t.ensureVisible(find.text('Mei Tan'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await _tap(t, find.text('Group classes'));
    await t.ensureVisible(find.text("Beginners' clinic"));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  group('Home', () {
    Map<String, dynamic> someoneNew({Map<String, dynamic>? find}) => {
      ..._example('home'),
      'next_lesson': null,
      'waiting_for_you': <Object?>[],
      'waiting_for_coach': <Object?>[],
      'coaches': <Object?>[],
      'find_coach': find,
    };

    testPhone('shows Find a coach when the API says so, and it opens the '
        'screen', (t) async {
      final app = _app(
        reply: (o) => o.path == _home
            ? jsonReply(
                200,
                someoneNew(
                  find: {
                    'title': 'No lessons yet',
                    'line': "Find a coach, or open your coach's link.",
                    'button': 'Find a coach',
                  },
                ),
              )
            : null,
      );
      await app.pump(t);
      expect(
        find.text("Find a coach, or open your coach's link."),
        findsOneWidget,
      );
      await _tap(t, find.text('Find a coach'));
      expect(_path(app), Routes.studentFind);
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentHome);
    });

    testPhone('says what is owed first, and leads to Your card', (t) async {
      final app = _app(
        reply: (o) => o.path == _home
            ? jsonReply(200, {
                ..._example('home'),
                'to_pay': {
                  'title': r'S$80 to pay',
                  'line': "You can't book another lesson until this is paid.",
                  'button': "See what's owed",
                },
              })
            : null,
      );
      await app.pump(t);
      expect(
        t.getTopLeft(find.text(r'S$80 to pay')).dy,
        lessThan(t.getTopLeft(find.text('Waiting for you')).dy),
      );
      await _tap(t, find.text("See what's owed"));
      expect(_path(app), Routes.studentCard);
    });

    testPhone('someone with no coach any more is still told what they owe, '
        'above Find a coach', (t) async {
      final app = _app(
        reply: (o) => o.path == _home
            ? jsonReply(200, {
                ...someoneNew(
                  find: {
                    'title': 'No lessons yet',
                    'line': "Find a coach, or open your coach's link.",
                    'button': 'Find a coach',
                  },
                ),
                'to_pay': {
                  'title': r'S$80 to pay',
                  'line': "You can't book another lesson until this is paid.",
                  'button': "See what's owed",
                },
              })
            : null,
      );
      await app.pump(t);
      expect(find.text(r'S$80 to pay'), findsOneWidget);
      expect(
        t.getTopLeft(find.text(r'S$80 to pay')).dy,
        lessThan(t.getTopLeft(find.text('No lessons yet')).dy),
      );
      await _tap(t, find.text("See what's owed"));
      expect(_path(app), Routes.studentCard);
    });

    testPhone('a payment to approve at an address the app does not know has '
        'its line and no button', (t) async {
      final app = _app(
        reply: (o) => o.path == _home
            ? jsonReply(200, {
                ..._example('home'),
                'to_approve': {
                  'title': '1 payment to approve',
                  'payments': [
                    {
                      'line': 'For your month of lessons.',
                      'approve': {
                        'label': 'Approve the payment',
                        'api_path': '/api/v1/student/payments/months/7',
                      },
                    },
                  ],
                },
              })
            : null,
      );
      await app.pump(t);
      expect(find.text('For your month of lessons.'), findsOneWidget);
      expect(find.text('Approve the payment'), findsNothing);
    });

    testPhone('says which payments the bank wants to approve, and that the '
        'card has expired', (t) async {
      final app = _app(
        reply: (o) => o.path == _home
            ? jsonReply(200, {
                ..._example('home'),
                'to_approve': {
                  'title': '2 payments to approve',
                  'payments': [
                    {
                      'line': 'For your lesson.',
                      'approve': {
                        'label': 'Approve the payment',
                        'api_path': '/api/v1/student/payments/lessons/7',
                      },
                    },
                    {
                      'line': 'For your class.',
                      'approve': {
                        'label': 'Approve the payment',
                        'api_path': '/api/v1/student/payments/class_places/8',
                      },
                    },
                  ],
                },
                'expired_card': {
                  'title': 'Your card has expired',
                  'line':
                      'Add a new one, or your booked lessons may be cancelled.',
                  'button': 'Change your card',
                },
              })
            : null,
      );
      await app.pump(t);
      double top(String text) => t.getTopLeft(find.text(text)).dy;
      expect(
        top('2 payments to approve'),
        lessThan(top('Your card has expired')),
      );
      expect(top('Your card has expired'), lessThan(top('Waiting for you')));
      await _tap(t, find.text('Approve the payment').last);
      expect(_path(app), Routes.studentClassPlacePayment('8'));
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      await _tap(t, find.text('Change your card'));
      expect(_path(app), Routes.studentCard);
    });

    testPhone('says a payment to fix in the words of the API', (t) async {
      const lost =
          "We can't hold the payment for Chloe's lesson on Sat 12 Dec, "
          "11:00 am any more. Fix it now: until it's held, Daniel can call "
          'the lesson off.';
      final app = _app(
        reply: (o) => o.path == _home
            ? jsonReply(200, {
                ..._example('home'),
                'to_approve': {
                  'title': '1 payment to fix',
                  'payments': [
                    {
                      'line': lost,
                      'approve': {
                        'label': 'Fix the payment',
                        'api_path': '/api/v1/student/payments/lessons/7',
                      },
                    },
                  ],
                },
              })
            : null,
      );
      await app.pump(t);
      expect(find.text('1 payment to fix'), findsOneWidget);
      expect(find.text(SgFormat.wholeTimes(lost)), findsOneWidget);
      await _tap(t, find.text('Fix the payment'));
      expect(_path(app), '/my/payments/lessons/7');
    });

    test('a Home kept from before the API said what is owed still reads', () {
      final kept = StudentHome.fromJson(
        _example('home')
          ..remove('to_pay')
          ..remove('to_approve')
          ..remove('expired_card'),
      );
      expect(kept.toPay, isNull);
      expect(kept.toApprove, isNull);
      expect(kept.expiredCard, isNull);
    });

    testPhone('has no Find a coach when the API sends none', (t) async {
      final app = _app(
        reply: (o) => o.path == _home ? jsonReply(200, someoneNew()) : null,
      );
      await app.pump(t);
      expect(find.text('No lessons yet'), findsOneWidget);
      expect(
        find.text("Open your coach's link, or ask for one."),
        findsOneWidget,
      );
      expect(find.text('Find a coach'), findsNothing);
    });

    testPhone('Lisa, who has a coach, sees no Find a coach', (t) async {
      final app = _app();
      await app.pump(t);
      expect(find.text('Find a coach'), findsNothing);
    });
  });

  testPhone('the booking screen has the heart, and it sends PUT', (t) async {
    const daniel = '/api/v1/student/coaches/daniel-reyes/favourite';
    final app = _app(
      reply: (o) => o.method == 'PUT' && o.path == daniel
          ? jsonReply(200, {
              'favourite': true,
              'heart_label': 'Remove Daniel Reyes from your favourites',
            })
          : null,
    );
    await app.pump(t);
    await _open(t, app, Routes.studentBook('daniel-reyes'));
    final heart = find.byType(FavouriteHeart);
    expect(heart, findsOneWidget);
    expect(_filled(t, heart), isFalse);
    await _tap(t, find.byTooltip('Add Daniel Reyes to your favourites'));
    expect(app.requestsTo('PUT', daniel), hasLength(1));
    expect(
      find.byTooltip('Remove Daniel Reyes from your favourites'),
      findsOneWidget,
    );
    expect(_filled(t, heart), isTrue);
    expect(t.getSize(heart), const Size(48, 48));

    // Taken out on hicoach.app since: opened again, it says so.
    await goTo(t, app, Routes.studentHome);
    await t.pumpAndSettle();
    await _open(t, app, Routes.studentBook('daniel-reyes'));
    expect(_filled(t, heart), isFalse);
  });

  testPhone('the booking screen has no heart when the API says not to show '
      'it', (t) async {
    final app = _app(
      reply: (o) => o.path == _booking
          ? jsonReply(200, {
              ..._example('booking'),
              'coach': {
                ...(_example('booking')['coach'] as Map<String, dynamic>),
                'heart': false,
              },
            })
          : null,
    );
    await app.pump(t);
    await _open(t, app, Routes.studentBook('daniel-reyes'));
    expect(find.text('Book Daniel Reyes'), findsOneWidget);
    expect(find.byType(FavouriteHeart), findsNothing);
  });

  group('the banner (slice 11, piece 10)', () {
    const bannerWords = '20% off your first package this December';

    Map<String, dynamic> withLink(String? link) => {
      ..._example('explore'),
      'banner': {
        ...(_example('explore')['banner'] as Map<String, dynamic>),
        'link_url': link,
      },
    };

    ResponseBody? Function(RequestOptions) answering(
      Map<String, dynamic> body,
    ) =>
        (o) => o.path == _explore ? jsonReply(200, body) : null;

    Finder banner() => find.byKey(const ValueKey('find-coach-banner'));

    testPhone('shows at the top, read out by its words, and opens its page '
        'in the app when the app has that screen', (t) async {
      final app = _app(
        reply: answering(withLink('https://hicoach.app/daniel-reyes')),
      );
      await app.pump(t);
      await _open(t, app);

      expect(banner(), findsOneWidget);
      expect(
        t.getSemantics(banner()),
        matchesSemantics(
          label: '20% off your first package this December',
          isImage: true,
          isLink: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      expect(
        t.getTopLeft(banner()).dy,
        lessThan(t.getTopLeft(find.byKey(const ValueKey('sport-null'))).dy),
        reason: 'above the filters',
      );
      expect(
        find.descendant(of: banner(), matching: find.text(bannerWords)),
        findsOneWidget,
        reason: "an image that doesn't load shows its words",
      );
      await _tap(t, banner());
      expect(_path(app), Routes.studentBook('daniel-reyes'));
    });

    testPhone('a page the app has no screen for opens in the browser; another '
        'site, or no link, opens nothing', (t) async {
      final opened = <Uri>[];
      for (final link in [
        'https://hicoach.app/terms',
        'https://evil.example/explore',
        null,
      ]) {
        final app = _app(reply: answering(withLink(link)), browser: opened);
        await app.pump(t);
        await _open(t, app);
        if (link != 'https://hicoach.app/terms') {
          expect(
            t.getSemantics(banner()),
            matchesSemantics(
              label: '20% off your first package this December',
              isImage: true,
            ),
            reason: '$link',
          );
        }
        await _tap(t, banner());
        expect(opened, [Uri.parse('https://hicoach.app/terms')]);
        expect(_path(app), Routes.studentFind);
      }
    });

    // As a coach's photo (avatar_test.dart): a browser draws a picture from
    // another site with a focus node of its own, and Tab stopped on it. That
    // node only exists in a browser, so this stands one in its place.
    testPhone('its picture takes no press of Tab', (t) async {
      final app = _app(reply: answering(withLink(null)));
      await app.pump(t);
      await _open(t, app);
      final picture = FocusNode();
      addTearDown(picture.dispose);
      picture
          .attach(
            t.element(
              find.descendant(of: banner(), matching: find.byType(Image)),
            ),
          )
          .reparent();
      expect(picture.canRequestFocus, isFalse);
    });

    testPhone('no banner while none is live, or from an older server', (
      t,
    ) async {
      final app = _app(
        reply: answering({..._example('explore'), 'banner': null}),
      );
      await app.pump(t);
      await _open(t, app);
      expect(banner(), findsNothing);
      expect(
        FindCoachPage.fromJson({..._example('explore')}..remove('banner'))
            .banner,
        isNull,
      );
    });
  });
}
