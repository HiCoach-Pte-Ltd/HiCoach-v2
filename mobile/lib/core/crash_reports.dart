import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sentry/sentry.dart';

/// Sentry's address for the app's reports, set at build time
/// (mobile/README.md). Without it nothing here runs.
const sentryDsn = String.fromEnvironment('SENTRY_DSN');

/// The most reports one run of the app sends: an error that comes back on
/// every frame would otherwise use up the month's.
const mostReports = 20;

/// Runs the app and sends the errors nobody caught in it to Sentry. The app
/// shows and logs them as it did before.
///
/// A report says the kind of error, the lines of code it went through, the
/// app's version and the phone's system version, and nothing about anybody: an
/// error's words can hold a name, a message or a web address.
///
/// shortcut: only errors in the app's Dart code, a crash inside the phone's own
/// code is in Play Console and App Store Connect. Move to sentry_flutter if
/// those are not enough.
void runWithCrashReports(
  VoidCallback run, {
  required String server,
  String dsn = sentryDsn,
  bool web = kIsWeb,
}) {
  if (dsn.isEmpty) return run();

  var sent = 0;
  final ready = Sentry.init((options) {
    options
      ..dsn = dsn
      ..debug = false
      ..environment = server.contains('staging') ? 'staging' : 'production'
      ..release = 'hicoach-app@${appBuildName ?? 'unknown'}'
      ..dist = appBuildNumber
      ..sendClientReports = false
      ..prependExceptionTypeIdentifier(_KindOfError())
      ..beforeSend = (event, _) => sent++ < mostReports ? _plain(event) : null;
  }).then((_) => true, onError: (_) => false);

  Future<void> send(Object error, StackTrace? stack, String from) async {
    if (!await ready) return;
    await Sentry.captureException(
      ThrowableMechanism(Mechanism(type: from, handled: false), error),
      stackTrace: stack,
    );
  }

  final onFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    onFlutterError?.call(details);
    unawaited(send(details.exception, details.stack, 'FlutterError'));
  };
  // The browser never calls PlatformDispatcher.onError.
  if (web) {
    final outside = Zone.current;
    runZonedGuarded(run, (error, stack) {
      unawaited(send(error, stack, 'runZonedGuarded'));
      outside.handleUncaughtError(error, stack);
    });
    return;
  }
  final onError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    unawaited(send(error, stack, 'PlatformDispatcher'));
    return onError?.call(error, stack) ?? false;
  };
  run();
}

/// The last step before a report leaves: a new one with only what is named
/// here, so nothing Sentry's library gathers can come along.
SentryEvent _plain(SentryEvent event) {
  final system = event.contexts.operatingSystem;
  return SentryEvent(
    eventId: event.eventId,
    timestamp: event.timestamp,
    platform: event.platform,
    level: event.level,
    release: event.release,
    dist: event.dist,
    environment: event.environment,
    // Asks Sentry not to work out the phone's internet address either.
    sdk: SdkVersion.fromJson({
      'name': event.sdk?.name ?? 'sentry.dart',
      'version': event.sdk?.version ?? '',
      'settings': {'infer_ip': 'never'},
    }),
    contexts: Contexts(
      operatingSystem: SentryOperatingSystem(
        name: system?.name,
        version: system?.version,
        build: system?.build,
      ),
    ),
    exceptions: [
      for (final error in event.exceptions ?? const <SentryException>[])
        SentryException(
          type: error.type,
          value: null,
          stackTrace: error.stackTrace,
          mechanism: Mechanism(
            type: error.mechanism?.type ?? 'generic',
            handled: error.mechanism?.handled,
          ),
        ),
    ],
    // Which build the lines of code belong to: store builds have their names
    // removed, and this finds them again.
    debugMeta: event.debugMeta,
  );
}

/// The kinds of error Sentry's library doesn't know by name. A store build has
/// its class names removed, so they can't be read from the error itself.
class _KindOfError implements ExceptionTypeIdentifier {
  @override
  String? identifyType(dynamic throwable) => switch (throwable) {
    DioException() => 'DioException',
    FlutterError() => 'FlutterError',
    MissingPluginException() => 'MissingPluginException',
    PlatformException() => 'PlatformException',
    _ => null,
  };
}
