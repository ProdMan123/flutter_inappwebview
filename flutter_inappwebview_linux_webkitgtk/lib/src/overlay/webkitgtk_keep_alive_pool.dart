import 'webview_controller_webkitgtk.dart';

/// Preserves native WebKitGTK overlay instances across widget disposal.
class WebKitGtkKeepAlivePool {
  WebKitGtkKeepAlivePool._();

  static final Map<String, _Entry> _entries = {};

  static int? viewIdFor(String? keepAliveId) {
    if (keepAliveId == null) return null;
    return _entries[keepAliveId]?.viewId;
  }

  static WebViewControllerWebKitGTK? controllerFor(String? keepAliveId) {
    if (keepAliveId == null) return null;
    return _entries[keepAliveId]?.controller;
  }

  /// Parks [controller] and returns a different view this replaces, if any.
  ///
  /// The caller must destroy the returned view: nothing else refers to it, so
  /// it would stay hidden with its web process running until the app exits.
  static WebViewControllerWebKitGTK? store({
    required String keepAliveId,
    required int viewId,
    required WebViewControllerWebKitGTK controller,
  }) {
    final previous = _entries[keepAliveId];
    _entries[keepAliveId] = _Entry(viewId: viewId, controller: controller);
    return previous != null && previous.viewId != viewId
        ? previous.controller
        : null;
  }

  static WebViewControllerWebKitGTK? release(String keepAliveId) {
    return _entries.remove(keepAliveId)?.controller;
  }
}

class _Entry {
  _Entry({required this.viewId, required this.controller});
  final int viewId;
  final WebViewControllerWebKitGTK controller;
}
