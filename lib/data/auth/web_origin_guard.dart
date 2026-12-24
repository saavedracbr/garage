import 'web_origin_guard_stub.dart'
    if (dart.library.js_interop) 'web_origin_guard_web.dart'
    as impl;

/// Rewrites numeric loopback hosts (`127.0.0.1`, `::1`) in [currentUri] to
/// `localhost` while preserving scheme, port, path, query, and fragment.
///
/// Returns `null` when [currentUri] is already on `localhost` or another host
/// that does not require redirection.
String? rewriteLoopbackIpToLocalhost(Uri currentUri) {
  final String host = currentUri.host.toLowerCase();
  if (host == '127.0.0.1' || host == '::1' || host == '[::1]') {
    return currentUri.replace(host: 'localhost').toString();
  }
  return null;
}

/// On Flutter Web, redirects numeric loopback origins (`127.0.0.1` / `::1`) to
/// `localhost` before opening a Firebase Auth popup so origin authorization
/// succeeds cleanly.
///
/// Returns `true` if a redirect was triggered, `false` otherwise (and always
/// `false` on non-Web platforms).
bool redirectLoopbackIpToLocalhost() =>
    impl.redirectLoopbackIpToLocalhostImpl(rewriteLoopbackIpToLocalhost);
