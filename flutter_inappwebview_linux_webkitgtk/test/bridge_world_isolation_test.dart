import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// WebKitGTK exposes a message handler registered in the page world to every
/// frame, the sandboxed mail body included, and cannot say which frame
/// posted. Handlers must stay in the isolated bridge world.
void main() {
  final source = File('linux/src/webview_webkitgtk.cc').readAsStringSync();

  test('message handlers are registered only in the bridge world', () {
    expect(source, contains('register_script_message_handler_in_world('));
    expect(
      RegExp(r'register_script_message_handler\s*\(').hasMatch(source),
      isFalse,
      reason: 'a page-world handler reaches every frame',
    );
  });

  test('the relay into that world runs in the top frame only', () {
    final relay = RegExp(
      r'webkit_user_script_new_for_world\(\s*kBridgeRelayScript,\s*'
      r'WEBKIT_USER_CONTENT_INJECT_TOP_FRAME',
    );
    expect(relay.hasMatch(source), isTrue);
  });
}
