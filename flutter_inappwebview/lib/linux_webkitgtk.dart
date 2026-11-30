/// The WebKitGTK Linux implementation's own API: overlay hooks and geometry,
/// custom schemes, the channel dispatcher and native health.
///
/// Re-exported here so an app can depend on `flutter_inappwebview` alone. The
/// umbrella already brings in `flutter_inappwebview_linux_webkitgtk` from the
/// same commit, so a second git dependency on it would only conflict.
library;

export 'package:flutter_inappwebview_linux_webkitgtk/flutter_inappwebview_linux_webkitgtk.dart';
