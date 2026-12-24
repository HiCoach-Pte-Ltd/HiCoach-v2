import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the browser is told of each move from here on: the address, and
/// whether it takes the place of the entry before it.
List<(String, bool)> browserHistory(WidgetTester t) {
  final told = <(String, bool)>[];
  final messenger = t.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      if (call.method == 'routeInformationUpdated') {
        final to = call.arguments as Map<Object?, Object?>;
        told.add((to['uri']! as String, to['replace']! as bool));
      }
      return null;
    });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.navigation, null),
  );
  return told;
}
