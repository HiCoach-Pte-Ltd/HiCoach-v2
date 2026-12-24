/// Outside the browser the app isn't left by closing a tab.
void askBeforeClosing(bool ask) {}

/// The path in the browser's address; none outside one.
String? browserPath() => null;

/// Outside the browser there is no history to step through.
Future<void> stepBackInHistory(int Function(List<Uri> pages, int at) steps) =>
    Future.value();
