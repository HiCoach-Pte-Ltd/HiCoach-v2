import 'dart:js_interop';

@JS('onbeforeunload')
external set _onBeforeUnload(JSFunction? handler);

/// While [ask] holds, the browser asks in its own words before the tab is
/// closed or refreshed, or goes to another site.
void askBeforeClosing(bool ask) =>
    _onBeforeUnload = ask ? ((JSAny? _) => ''.toJS).toJS : null;
