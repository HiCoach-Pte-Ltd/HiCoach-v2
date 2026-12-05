import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../core/auth/session_controller.dart';
import '../core/auth/social_sign_in.dart';
import '../core/auth/token_store.dart';

/// The API address, set at build time: `--dart-define=API_BASE_URL=https://...`.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

final tokenStoreProvider = Provider<TokenStore>((_) => SecureTokenStore());

final socialSignInProvider = Provider<SocialSignIn>(
  (_) => PluginSocialSignIn(),
);

/// Tests replace this to fake the network.
final dioProvider = Provider<Dio>((_) => Dio());

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    baseUrl: apiBaseUrl,
    tokens: ref.watch(tokenStoreProvider),
    dio: ref.watch(dioProvider),
    // Read lazily: the session controller itself uses this client.
    onUnauthorized: (sent) =>
        ref.read(sessionControllerProvider.notifier).onUnauthorized(sent),
  ),
);

/// The current instant. Screens read "now" from here (and convert with
/// `SgFormat.toSingapore`) so tests can pin the time.
final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);
