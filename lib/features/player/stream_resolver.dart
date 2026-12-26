/// Tries several stream candidates for one track until one really opens.
library;

/// Calls [open] for each candidate until one succeeds. A candidate is never
/// tried twice. Throws the last error when none of them opens.
Future<void> openFirstPlayable(
  Stream<String> candidates,
  Future<void> Function(String candidate) open, {
  required bool Function() isCancelled,
  int maxAttempts = 3,
}) async {
  final tried = <String>{};
  Object? lastError;
  await for (final candidate in candidates) {
    if (isCancelled()) return;
    if (!tried.add(candidate)) continue;
    try {
      await open(candidate);
      return;
    } catch (error) {
      lastError = error;
    }
    if (tried.length >= maxAttempts) break;
  }
  if (isCancelled()) return;
  throw lastError ?? StateError('no playable source');
}

/// Errors that say the network is down or slow, not that the track is
/// unavailable. Such a track must not be skipped.
bool isNetworkError(String error) => RegExp(
      'SocketException|Failed host lookup|UnknownHost|Unable to resolve host|'
      'Network is unreachable|Connection (refused|reset|closed|timed out)|'
      'TimeoutException|NEWPIPE_TIMEOUT|did not resolve|reCAPTCHA|HTTP 50[24]',
      caseSensitive: false,
    ).hasMatch(error);
