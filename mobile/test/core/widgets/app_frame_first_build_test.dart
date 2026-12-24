import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:material_ui/material_ui.dart'
    show FlutterError, FlutterErrorDetails;

import '../../support/fake_api.dart';

/// The very first build of the app, which `runApp` does outside a frame. A
/// `testWidgets` has built something already, so this is a plain test, alone
/// in its file and in its process (tool/bundle_tests.dart).
void main() {
  test('the first build of the app reports no error', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    expect(binding.rootElement, isNull);
    final app = TestApp(reply: (o) => errorReply(404, 'not_found'));
    addTearDown(app.container.dispose);
    final errors = <FlutterErrorDetails>[];
    final before = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = before);

    binding.attachRootWidget(
      binding.wrapWithDefaultView(
        UncontrolledProviderScope(
          container: app.container,
          child: const HiCoachApp(),
        ),
      ),
    );
    expect(errors.map((e) => e.exceptionAsString()), isEmpty);
  });
}
