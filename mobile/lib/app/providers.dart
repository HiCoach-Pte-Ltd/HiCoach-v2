import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../core/auth/token_store.dart';

/// The API address, set at build time: `--dart-define=API_BASE_URL=https://...`.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// In memory until the secure-storage store arrives with sign-in (Task 8).
final tokenStoreProvider = Provider<TokenStore>((_) => InMemoryTokenStore());

final apiClientProvider = Provider<ApiClient>(
  (ref) =>
      ApiClient(baseUrl: apiBaseUrl, tokens: ref.watch(tokenStoreProvider)),
);
