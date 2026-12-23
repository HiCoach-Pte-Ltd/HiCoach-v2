import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:hi_coach/core/api/send_once.dart';

void main() {
  const lost = ApiError('no_answer', 'lost', 0);
  const unsent = ApiError('network_error', 'not sent', 0);
  const refused = ApiError('invalid_message', 'refused', 422);

  late SendOnce once;
  late Set<String> server;
  late int sends;
  late int looks;
  setUp(() {
    once = SendOnce();
    server = {'old'};
    sends = 0;
    looks = 0;
  });

  /// Sends [what]: the server keeps it when [arrives], and [error] is what the
  /// app sees; [blind] when looking fails too.
  Future<Object?> press({
    String what = 'hello',
    bool arrives = true,
    Object? error,
    bool blind = false,
    Set<String>? before = const {'old'},
  }) => once(
    what,
    before: before,
    now: () async {
      looks++;
      if (blind) throw unsent;
      return {...server};
    },
    send: () async {
      sends++;
      if (arrives) server.add('new $sends');
      if (error != null) throw error;
      return null;
    },
  );

  test('answered, it is sent and nothing else is asked', () async {
    expect(await press(), isNull);
    expect((sends, looks), (1, 0));
  });

  test('an answer lost after it arrived counts as sent', () async {
    expect(await press(error: lost), 'new 1');
    expect(sends, 1);
    // The same again is meant: it goes.
    expect(await press(before: {...server}), isNull);
    expect(sends, 2);
  });

  test('lost without arriving, the next press looks, then sends', () async {
    await expectLater(press(arrives: false, error: lost), throwsA(lost));
    expect(await press(), isNull);
    expect((sends, looks), (2, 2));
  });

  test('the server finished later: the next press sends nothing', () async {
    await expectLater(press(arrives: false, error: lost), throwsA(lost));
    server.add('late');
    // The screen shows it by now, so it is in what was there before too.
    expect(await press(before: {'old', 'late'}), 'late');
    expect(sends, 1);
  });

  test('with no signal to look, the next press sends nothing', () async {
    await expectLater(press(error: lost, blind: true), throwsA(lost));
    await expectLater(press(blind: true), throwsA(unsent));
    expect(sends, 1);
    expect(await press(), 'new 1');
    expect(sends, 1);
  });

  test('something else is not taken for the one that was lost', () async {
    await expectLater(press(error: lost, blind: true), throwsA(lost));
    expect(await press(what: 'bye', before: {'old', 'new 1'}), isNull);
    expect(sends, 2);
  });

  test('refused, or never sent, nothing is looked for', () async {
    for (final error in [refused, unsent]) {
      await expectLater(press(arrives: false, error: error), throwsA(error));
    }
    expect((sends, looks), (2, 0));
  });

  test('what was there before is asked for when it is not known', () async {
    expect(await press(before: null, error: lost), 'new 1');
    expect((sends, looks), (1, 2));
  });
}
