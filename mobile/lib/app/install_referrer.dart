import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:play_install_referrer/play_install_referrer.dart';

import '../core/auth/token_store.dart';
import 'web_links.dart';

/// Google Play's install referrer: the words a Google Play link carried
/// ("coach=daniel-reyes"), which the Play Store hands the app after it is
/// installed from that link. Tests replace it.
abstract class InstallReferrer {
  /// Throws when the Play Store can't be asked (no Play services, a timeout).
  Future<String?> read();
}

class PlayStoreReferrer implements InstallReferrer {
  @override
  Future<String?> read() async =>
      (await PlayInstallReferrer.installReferrer).installReferrer;
}

final installReferrerProvider = Provider<InstallReferrer>(
  (_) => PlayStoreReferrer(),
);

/// Set once the install referrer has been read on this phone. Android clears
/// it when the app is uninstalled, so a fresh install reads it again.
final installReferrerReadProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_install_referrer_read'),
);

/// Only Google Play has an install referrer: not iOS, not the browser build.
final isAndroidProvider = Provider<bool>(
  (_) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
);

/// The coach whose booking page the app was installed from (spec, "Deep
/// links": on Android the coach is remembered through a fresh install), or
/// null. The Play Store is asked once: after one answer it is never asked
/// again, so the coach's page opens once. If asking fails, the next start
/// asks again.
Future<String?> coachFromInstall({
  required bool android,
  required InstallReferrer referrer,
  required TokenStore readBefore,
}) async {
  if (!android) return null;
  try {
    if (await readBefore.read() != null) return null;
    final words = await referrer.read();
    await readBefore.write('read');
    return coachIn(words);
  } catch (_) {
    return null;
  }
}

/// The coach a Google Play link's referrer names: `coach=daniel-reyes`, as
/// hicoach.app's booking page writes it, read whether the Play Store hands it
/// back decoded or not. Null when it names no coach, or a name that can't be
/// one (Play's own `utm_source=google-play&utm_medium=organic`, for example).
String? coachIn(String? words) {
  if (words == null || words.isEmpty) return null;
  try {
    final text = words.contains('=') ? words : Uri.decodeComponent(words);
    final coach = Uri.splitQueryString(text)['coach'];
    return coach != null && isCoachSlug(coach) ? coach : null;
  } catch (_) {
    return null; // a broken %-escape
  }
}
