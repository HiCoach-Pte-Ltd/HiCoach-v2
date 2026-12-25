import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/places/place_field.dart';
import 'package:hi_coach/features/places/place_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart' show readExample;
import '../lesson/lesson_support.dart';
import '../links/group_class_test.dart' show classApp, classExample, classId;
import '../links/links_test.dart'
    show
        FakeSharing,
        field,
        lessonId,
        linkJson,
        linksApp,
        open,
        sentBody,
        tapText,
        typeIn;

const placesPath = '/api/v1/places';
const searchPath = '$placesPath/search';
const linksPath = '/api/v1/coach/lesson_links';
const courtLine = 'Court or meeting point (optional)';
const kallangAddress = 'Kallang Tennis Centre, 52 Stadium Rd, Singapore';
const mapsUrl =
    'https://www.google.com/maps/search/?api=1&query=Kallang+Tennis+Centre'
    '&query_place_id=ChIJkallang01';

/// A place the coach used before, as `recent` lists it.
const farrer = {
  'place_id': 'place-farrer',
  'name': 'Farrer Park Tennis Centre',
  'address': 'Farrer Park Tennis Centre, Rutland Rd, Singapore',
};

Map<String, dynamic> get savedExample =>
    readExample('place')! as Map<String, dynamic>;

String get savedId =>
    (savedExample['place']! as Map<String, dynamic>)['id']! as String;

/// Place search as the API answers it (docs/api/examples/places.json and
/// place.json): suggestions once something is typed, and the last places.
ResponseBody? placesReply(
  RequestOptions o, {
  List<Map<String, dynamic>> recent = const [],
}) {
  if (o.path != placesPath && o.path != searchPath) return null;
  if (o.method == 'POST' && o.path == placesPath) {
    return jsonReply(200, savedExample);
  }
  final found = deepCopy(readExample('places'))! as Map<String, dynamic>;
  found['recent'] = recent;
  if (o.path == placesPath) found['suggestions'] = <Object>[];
  return jsonReply(200, found);
}

ResponseBody? linkMade(RequestOptions o) =>
    o.method == 'POST' && o.path == linksPath
    ? jsonReply(201, {'lesson_id': lessonId, 'link': linkJson})
    : null;

/// The searches sent (the box also asks once, with no words, for the coach's
/// last places).
List<RequestOptions> searches(TestApp app) =>
    app.requestsTo('POST', searchPath).toList();

Map<String, dynamic> sentWords(RequestOptions r) =>
    r.data! as Map<String, dynamic>;

/// Longer than the pause the box waits after the last letter.
Future<void> pause(WidgetTester t) async {
  await t.pump(const Duration(milliseconds: 400));
  await t.pumpAndSettle();
}

Future<void> tapKey(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

/// The example lesson, outside a series, at a picked place.
Map<String, dynamic> lessonAtPickedPlace() {
  final j = deepCopy(readExample('coach_lesson'))! as Map<String, dynamic>;
  j['edit'] = {
    'scopes': ['this_lesson'],
  };
  j['place'] = {'id': 'place-1', 'detail': 'Court 3', 'maps_url': mapsUrl};
  return j;
}

void main() {
  test('the search example parses', () {
    final found = PlaceSearch.fromJson(
      readExample('places')! as Map<String, dynamic>,
    );
    expect(found.suggestions.map((s) => s.name), [
      'Kallang Tennis Centre',
      'Kallang Squash Centre',
    ]);
    expect(found.suggestions.first.googlePlaceId, 'ChIJkallang01');
    expect(found.recent, isEmpty);
    expect(found.credit, 'Google Maps');
    expect(found.minLetters, 3);
    expect(RecentPlace.fromJson(farrer).placeId, 'place-farrer');
  });

  test('a lesson from before places were picked has no place', () {
    const none = LessonPlace();
    expect([none.id, none.detail, none.mapsUrl], [null, null, null]);
    final old = LessonPlace.fromJson(null);
    expect([old.id, old.detail, old.mapsUrl], [null, null, null]);
  });

  test('the box keeps the picked place only while its words stay', () {
    final place = PlaceFieldController();
    addTearDown(place.dispose);
    expect(place.toJson(), {'location_name': ''});

    place.pick(
      placeId: 'p1',
      name: 'Kallang Tennis Centre',
      address: kallangAddress,
    );
    place.detail.text = ' Court 3 ';
    expect(place.toJson(), {
      'location_name': 'Kallang Tennis Centre',
      'place_id': 'p1',
      'location_detail': 'Court 3',
    });

    place.text.text = 'Kallang Tennis Centre, back gate';
    expect(place.placeId, isNull);
    expect(place.address, isNull);
    expect(place.toJson(), {
      'location_name': 'Kallang Tennis Centre, back gate',
      'location_detail': 'Court 3',
    });

    place.text.text = 'Kallang Tennis Centre ';
    expect(place.placeId, 'p1');
  });

  test('each search gets its own made-up id', () {
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    final a = newPlaceSession();
    expect(a, matches(uuid));
    expect(newPlaceSession(), isNot(a));
  });

  group('the place box on New lesson', () {
    testPhone('searches after a pause; picking saves the place', (t) async {
      final app = await open(
        t,
        linksApp(reply: (o) => placesReply(o) ?? linkMade(o)),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');

      // Two letters ask nothing.
      await typeIn(t, 'Place', 'ka');
      await pause(t);
      expect(searches(app), isEmpty);

      // Letters typed in a row make one request, for the last of them.
      await typeIn(t, 'Place', 'kal');
      await t.pump(const Duration(milliseconds: 200));
      await typeIn(t, 'Place', 'kall');
      await pause(t);
      expect(searches(app).map((r) => sentWords(r)['q']), ['kall']);
      final session = sentWords(searches(app).single)['session'];
      // What is typed stays out of the address.
      expect(searches(app).single.queryParameters, isEmpty);
      expect(session, isNotNull);

      expect(find.text('Pick the place'), findsOneWidget);
      expect(find.text('Kallang Tennis Centre'), findsOneWidget);
      expect(find.text('52 Stadium Rd, Singapore'), findsOneWidget);
      expect(find.text('Kallang Squash Centre'), findsOneWidget);
      expect(find.text('Google Maps'), findsOneWidget);

      await tapKey(t, 'place-suggestion-0');
      expect(sentBody(app, 'POST', placesPath), {
        'google_place_id': 'ChIJkallang01',
        'session': session,
      });
      expect(find.byKey(const Key('place-picked')), findsOneWidget);
      expect(find.text(kallangAddress), findsOneWidget);
      expect(find.text('Pick the place'), findsNothing);
      expect(find.text('Kallang Squash Centre'), findsNothing);

      await typeIn(t, courtLine, 'Court 3');
      await tapText(t, 'Send lesson link');
      final body = sentBody(app, 'POST', linksPath);
      expect(body['location_name'], 'Kallang Tennis Centre');
      expect(body['place_id'], savedId);
      expect(body['location_detail'], 'Court 3');
    });

    testPhone('lists the last places before typing; one is picked with no '
        'request', (t) async {
      final app = await open(
        t,
        linksApp(reply: (o) => placesReply(o, recent: [farrer]) ?? linkMade(o)),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');
      expect(find.text('Your last places'), findsNothing);

      await t.ensureVisible(field('Place'));
      await t.pumpAndSettle();
      await t.tap(field('Place'));
      await t.pumpAndSettle();
      expect(find.text('Your last places'), findsOneWidget);
      expect(find.text('Farrer Park Tennis Centre'), findsOneWidget);
      // Google's credit goes with Google's suggestions only.
      expect(find.text('Google Maps'), findsNothing);

      await tapKey(t, 'place-recent-0');
      expect(find.text('Your last places'), findsNothing);
      expect(find.byKey(const Key('place-picked')), findsOneWidget);
      expect(app.requestsTo('POST', placesPath), isEmpty);
      expect(searches(app), isEmpty);

      await tapText(t, 'Send lesson link');
      final body = sentBody(app, 'POST', linksPath);
      expect(body['location_name'], 'Farrer Park Tennis Centre');
      expect(body['place_id'], 'place-farrer');
      expect(body.containsKey('location_detail'), isFalse);
    });

    testPhone('Enter twice on a suggestion asks for the place once', (t) async {
      final app = await open(
        t,
        linksApp(reply: (o) => placesReply(o) ?? linkMade(o)),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Kall');
      await pause(t);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('place-picked')), findsOneWidget);
      expect(app.requestsTo('POST', placesPath), hasLength(1));
    });

    testPhone('Tab goes from the box through the last places to the next box, '
        'and Enter picks one', (t) async {
      final app = await open(
        t,
        linksApp(reply: (o) => placesReply(o, recent: [farrer]) ?? linkMade(o)),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');
      await t.ensureVisible(field('Place'));
      await t.pumpAndSettle();
      await t.tap(field('Place'));
      await t.pumpAndSettle();
      Future<void> press(LogicalKeyboardKey key) async {
        await t.sendKeyEvent(key);
        await t.pumpAndSettle();
      }

      bool typingIn(String label) => t
          .widget<EditableText>(
            find.descendant(
              of: field(label),
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus;

      await press(LogicalKeyboardKey.tab);
      expect(find.text('Your last places'), findsOneWidget);
      expect(typingIn('Place'), isFalse);
      await press(LogicalKeyboardKey.tab);
      expect(typingIn(courtLine), isTrue);
      expect(find.text('Your last places'), findsNothing);

      await t.tap(field('Place'));
      await t.pumpAndSettle();
      await press(LogicalKeyboardKey.tab);
      await press(LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('place-picked')), findsOneWidget);
      await press(LogicalKeyboardKey.tab);
      expect(typingIn(courtLine), isTrue);
      await tapText(t, 'Send lesson link');
      expect(sentBody(app, 'POST', linksPath)['place_id'], 'place-farrer');
    });

    testPhone(
      'the box is the same one to a screen reader while it is typed in: '
      'in a browser a new one would lose the letters',
      (t) async {
        final handle = t.ensureSemantics();
        await open(t, linksApp(reply: placesReply), Routes.lessonLink);
        await tapText(t, 'Lisa Moh');
        await t.ensureVisible(field('Place'));
        await t.pumpAndSettle();
        int box() => t
            .getSemantics(
              find.descendant(
                of: field('Place'),
                matching: find.byType(EditableText),
              ),
            )
            .id;
        final before = box();
        await t.tap(field('Place'));
        await t.pumpAndSettle();
        expect(box(), before);
        await typeIn(t, 'Place', 'Kall');
        await pause(t);
        expect(find.byKey(const Key('place-suggestion-0')), findsOneWidget);
        expect(box(), before);
        handle.dispose();
      },
    );

    testPhone("says so when place search isn't working, and sends the words "
        'as typed', (t) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) => o.path == placesPath || o.path == searchPath
              ? errorReply(503, 'places_unavailable')
              : linkMade(o),
        ),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Condo court');
      await pause(t);
      expect(find.text('test message for places_unavailable'), findsOneWidget);
      expect(find.text('Pick the place'), findsNothing);

      await tapText(t, 'Send lesson link');
      final body = sentBody(app, 'POST', linksPath);
      expect(body['location_name'], 'Condo court');
      expect(body.containsKey('place_id'), isFalse);
    });

    testPhone('what a search finds is scrolled into sight, and the box '
        'stays', (t) async {
      await open(
        t,
        linksApp(reply: (o) => placesReply(o) ?? linkMade(o)),
        Routes.lessonLink,
      );
      // A phone with its keyboard open.
      t.view.physicalSize = Size(t.view.physicalSize.width, 480);
      await t.pumpAndSettle();
      await typeIn(t, 'Place', 'kall');
      // The box just above the keyboard, where a phone puts it.
      await Scrollable.ensureVisible(
        t.element(find.text('kall')),
        alignment: 0.95,
      );
      await t.pump();
      expect(t.getBottomLeft(find.text('kall')).dy, greaterThan(400));
      await pause(t);
      expect(find.text('Kallang Tennis Centre').hitTestable(), findsOneWidget);
      expect(find.text('Kallang Squash Centre').hitTestable(), findsOneWidget);
      expect(find.text('kall').hitTestable(), findsOneWidget);
    });

    testPhone('says when nothing was found', (t) async {
      await open(
        t,
        linksApp(
          reply: (o) => o.path == searchPath
              ? jsonReply(200, {
                  'suggestions': <Object>[],
                  'recent': <Object>[],
                  'credit': 'Google Maps',
                  'min_letters': 3,
                })
              : null,
        ),
        Routes.lessonLink,
      );
      await typeIn(t, 'Place', 'zzzz');
      await pause(t);
      expect(find.textContaining('No place found for that.'), findsOneWidget);
    });

    testPhone('shows the sentence when a typed place is refused', (t) async {
      await open(
        t,
        linksApp(
          reply: (o) => o.method == 'POST' && o.path == linksPath
              ? errorReply(422, 'place_pick')
              : null,
        ),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Condo court');
      await tapText(t, 'Send lesson link');
      expect(find.text('test message for place_pick'), findsOneWidget);
      expect(find.text('Send a lesson link'), findsOneWidget);
    });
  });

  group('a lesson at a picked place', () {
    testPhone('shows the court line and opens Google Maps', (t) async {
      final sharing = FakeSharing();
      await open(
        t,
        linksApp(
          lesson: lessonAtPickedPlace(),
          overrides: [sharingProvider.overrideWithValue(sharing)],
        ),
        Routes.lesson(lessonId),
      );
      expect(find.text('Court 3 · Lisa books the court'), findsOneWidget);
      await tapText(t, 'Open in Google Maps');
      expect(sharing.opened, [Uri.parse(mapsUrl)]);
    });

    testPhone('a place that was only typed has no Google Maps row', (t) async {
      await open(
        t,
        linksApp(
          lesson:
              deepCopy(readExample('coach_lesson'))! as Map<String, dynamic>,
        ),
        Routes.lesson(lessonId),
      );
      expect(find.text('Lisa books the court'), findsOneWidget);
      expect(find.text('Open in Google Maps'), findsNothing);
    });

    testPhone('Edit details changes the court line on its own', (t) async {
      final lesson = lessonAtPickedPlace();
      final app = await open(
        t,
        linksApp(
          lesson: lesson,
          reply: (o) => o.method == 'PATCH' ? jsonReply(200, lesson) : null,
        ),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      // The words are already a picked place.
      expect(find.byKey(const Key('place-picked')), findsOneWidget);
      await typeIn(t, courtLine, 'Court 4');
      await tapText(t, 'Save');
      expect(sentBody(app, 'PATCH', '/api/v1/coach/lessons/$lessonId'), {
        'scope': 'this_lesson',
        'location_detail': 'Court 4',
      });
    });

    testPhone('Edit details sends new words without the old place', (t) async {
      final lesson = lessonAtPickedPlace();
      final app = await open(
        t,
        linksApp(
          lesson: lesson,
          reply: (o) => o.method == 'PATCH' ? jsonReply(200, lesson) : null,
        ),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      await typeIn(t, 'Place', 'Condo court, back gate');
      expect(find.byKey(const Key('place-picked')), findsNothing);
      await tapText(t, 'Save');
      expect(sentBody(app, 'PATCH', '/api/v1/coach/lessons/$lessonId'), {
        'scope': 'this_lesson',
        'location_name': 'Condo court, back gate',
        'location_detail': 'Court 3',
      });
    });
  });

  testPhone('a group class at a picked place shows the court line and opens '
      'Google Maps', (t) async {
    final sharing = FakeSharing();
    final details = classExample();
    (details['group_class']! as Map<String, dynamic>)['place'] = {
      'id': 'place-1',
      'detail': 'Court 3',
      'maps_url': mapsUrl,
    };
    await open(
      t,
      classApp(
        details: details,
        overrides: [sharingProvider.overrideWithValue(sharing)],
      ),
      Routes.groupClass(classId),
    );
    expect(find.text('Kallang Tennis Centre · Court 3'), findsOneWidget);
    await tapText(t, 'Open in Google Maps');
    expect(sharing.opened, [Uri.parse(mapsUrl)]);
  });
}
