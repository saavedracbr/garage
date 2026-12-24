import 'package:web/web.dart' as web;

/// Web implementation using `package:web` (`dart:js_interop`, zero `dart:html`).
///
/// Redirects `127.0.0.1` / `::1` to `localhost` via `window.location.replace`
/// so Firebase Auth popup sign-in runs on the pre-authorized `localhost` origin.
bool redirectLoopbackIpToLocalhostImpl(String? Function(Uri) rewriter) {
  final String hostname = web.window.location.hostname.toLowerCase();
  if (hostname != '127.0.0.1' && hostname != '::1' && hostname != '[::1]') {
    return false;
  }
  final Uri? currentUri = Uri.tryParse(web.window.location.href);
  if (currentUri == null) {
    return false;
  }
  final String? targetUrl = rewriter(currentUri);
  if (targetUrl == null) {
    return false;
  }
  web.window.location.replace(targetUrl);
  return true;
}
