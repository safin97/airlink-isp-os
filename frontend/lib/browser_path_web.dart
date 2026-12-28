import 'package:web/web.dart' as web;

/// Changes the address in the browser bar without reloading the page.
void setBrowserPath(String path) {
  try {
    if (web.window.location.pathname != path) {
      web.window.history.replaceState(
        null,
        '',
        path + web.window.location.search,
      );
    }
  } catch (_) {
    // The address bar is only a convenience; the app works without it.
  }
}
