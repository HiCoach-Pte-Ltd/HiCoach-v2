import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/scheduler.dart';

@JS('onbeforeunload')
external set _onBeforeUnload(JSFunction? handler);

@JS('location.hash')
external String get _hash;

/// While [ask] holds, the browser asks in its own words before the tab is
/// closed or refreshed, or goes to another site.
void askBeforeClosing(bool ask) =>
    _onBeforeUnload = ask ? ((JSAny? _) => ''.toJS).toJS : null;

/// The path in the browser's address.
String? browserPath() =>
    Uri.tryParse(_hash.isEmpty ? '' : _hash.substring(1))?.path;

/// The browser's own list of the app's pages; null in a browser without one.
@JS('navigation')
external _Navigation? get _navigation;

extension type _Navigation(JSObject _) implements JSObject {
  external JSArray<_Entry> entries();
  external _Entry? get currentEntry;
}

extension type _Entry(JSObject _) implements JSObject {
  external String? get url;
  external int get index;
}

@JS('history.go')
external void _go(int by);

@JS('addEventListener')
external void _listen(String event, JSFunction heard, bool capture);

@JS('removeEventListener')
external void _unlisten(String event, JSFunction heard, bool capture);

extension type _Event(JSObject _) implements JSObject {
  external void stopImmediatePropagation();
}

/// Goes back the [steps] asked for in the browser's history, given its pages
/// and which of them is open. The page it comes to is the one on the screen, so
/// the app isn't told: it would read its place again, and what waits for a
/// page to close would wait for ever.
Future<void> stepBackInHistory(
  int Function(List<Uri> pages, int at) steps,
) async {
  // The app's last move reaches the address after the frame that shows it.
  await SchedulerBinding.instance.endOfFrame;
  await Future<void>.delayed(Duration.zero);
  final history = _navigation;
  final at = history?.currentEntry?.index;
  if (history == null || at == null || at < 0) return;
  final pages = [
    for (final entry in history.entries().toDart) _appPage(entry.url),
  ];
  final back = steps(pages, at);
  if (back == 0) return;
  final came = Completer<void>();
  final heard = ((_Event event) {
    event.stopImmediatePropagation();
    if (!came.isCompleted) came.complete();
  }).toJS;
  _listen('popstate', heard, true);
  _go(-back);
  await came.future.timeout(const Duration(seconds: 1), onTimeout: () {});
  _unlisten('popstate', heard, true);
}

/// The app's page in [url]'s fragment.
Uri _appPage(String? url) =>
    Uri.tryParse(Uri.tryParse(url ?? '')?.fragment ?? '') ?? Uri();
