import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_linux_webkitgtk/flutter_inappwebview_linux_webkitgtk.dart';
import 'package:flutter_inappwebview_linux_webkitgtk/src/overlay/webkitgtk_channel_dispatcher.dart';
import 'package:flutter_inappwebview_linux_webkitgtk/src/overlay/webkitgtk_keep_alive_pool.dart';
import 'package:flutter_inappwebview_linux_webkitgtk/src/overlay/webview_controller_webkitgtk.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('webview_webkitgtk');


Future<dynamic> _nativeCall(String method, Object? arguments) async {
  const codec = StandardMethodCodec();
  final reply = Completer<ByteData?>();
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
    _channel.name,
    codec.encodeMethodCall(MethodCall(method, arguments)),
    reply.complete,
  );
  return codec.decodeEnvelope((await reply.future)!);
}

Widget _host(LinuxWebKitGtkInAppWebViewWidget widget) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 400,
          child: Builder(builder: widget.build),
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <MethodCall>[];
  Future<Object?> Function(MethodCall) nativeHandler = (_) async => null;

  setUp(() {
    calls.clear();
    nativeHandler = (_) async => null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return nativeHandler(call);
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  group('bridge messages always settle the page promise', () {
    const viewId = 501;
    Future<dynamic> Function(MethodCall)? handler;

    tearDown(() {
      if (handler != null) {
        WebKitGtkChannelDispatcher.unregisterView(viewId, handler!);
      }
      handler = null;
    });

    test('a throwing handler rejects with the message id', () async {
      handler = (_) async => throw StateError('boom');
      WebKitGtkChannelDispatcher.registerView(viewId, handler!);

      final reply = jsonDecode(
        await _nativeCall('onMessage', {
          'viewId': viewId,
          'name': 'emailComposer',
          'payload': '{"id":"d:3","args":[]}',
        }) as String,
      ) as Map;

      expect(reply['id'], 'd:3');
      expect(reply['error'], contains('boom'));
    });

    test('a null result rejects with the message id', () async {
      handler = (_) async => null;
      WebKitGtkChannelDispatcher.registerView(viewId, handler!);

      final reply = jsonDecode(
        await _nativeCall('onMessage', {
          'viewId': viewId,
          'name': 'emailComposer',
          'payload': '{"id":"d:4","args":[]}',
        }) as String,
      ) as Map;

      expect(reply['id'], 'd:4');
      expect(reply['error'], isNotNull);
    });
  });

  group('custom scheme requests', () {
    const viewId = 601;
    const peerId = 602;

    test('a miss asks only the requesting view, once', () async {
      var own = 0;
      var peer = 0;
      Future<dynamic> ownHandler(MethodCall _) async {
        own++;
        return null;
      }

      Future<dynamic> peerHandler(MethodCall _) async {
        peer++;
        return {'data': Uint8List.fromList([1])};
      }

      WebKitGtkChannelDispatcher.registerView(viewId, ownHandler);
      WebKitGtkChannelDispatcher.registerView(peerId, peerHandler);
      addTearDown(() {
        WebKitGtkChannelDispatcher.unregisterView(viewId, ownHandler);
        WebKitGtkChannelDispatcher.unregisterView(peerId, peerHandler);
      });

      final result = await _nativeCall('onLoadResourceWithCustomScheme', {
        'viewId': viewId,
        'request': {'url': 'appmsg://local/missing', 'method': 'GET'},
      });

      expect(result, isNull);
      expect(own, 1);
      expect(peer, 0);
    });
  });

  group('view ownership', () {
    test('an old widget cannot remove the handler that replaced it', () {
      const viewId = 701;
      Future<dynamic> oldHandler(MethodCall _) async => null;
      Future<dynamic> newHandler(MethodCall _) async => null;

      WebKitGtkChannelDispatcher.registerView(viewId, oldHandler);
      WebKitGtkChannelDispatcher.registerView(viewId, newHandler);

      expect(WebKitGtkChannelDispatcher.unregisterView(viewId, oldHandler),
          isFalse);
      expect(WebKitGtkChannelDispatcher.ownsView(viewId, newHandler), isTrue);
      expect(WebKitGtkChannelDispatcher.unregisterView(viewId, newHandler),
          isTrue);
    });

    test('parking a second view hands back the one it replaces', () {
      final first = WebViewControllerWebKitGTK(801);
      final second = WebViewControllerWebKitGTK(802);
      addTearDown(() => WebKitGtkKeepAlivePool.release('pool-test'));

      expect(
        WebKitGtkKeepAlivePool.store(
          keepAliveId: 'pool-test',
          viewId: 801,
          controller: first,
        ),
        isNull,
      );
      expect(
        WebKitGtkKeepAlivePool.store(
          keepAliveId: 'pool-test',
          viewId: 802,
          controller: second,
        ),
        same(first),
      );
    });

    test('concurrent dispose reaches native once', () async {
      final controller = WebViewControllerWebKitGTK(901);

      await Future.wait([controller.dispose(), controller.dispose()]);

      expect(calls.where((c) => c.method == 'dispose'), hasLength(1));
    });
  });

  group('overlay widget', () {
    testWidgets('a view whose widget left during create is destroyed',
        (tester) async {
      final created = Completer<Object?>();
      nativeHandler = (call) async =>
          call.method == 'create' ? created.future : null;

      await tester.pumpWidget(
        _host(LinuxWebKitGtkInAppWebViewWidget(
          PlatformInAppWebViewWidgetCreationParams(),
        )),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      expect(calls.where((c) => c.method == 'dispose'), isEmpty);

      created.complete(null);
      await tester.pump();

      final dispose = calls.lastWhere((c) => c.method == 'dispose');
      expect((dispose.arguments as Map)['keepAlive'], isFalse);
    });

    testWidgets('a failed create shows the error, not the spinner',
        (tester) async {
      nativeHandler = (call) async {
        if (call.method == 'create') {
          throw PlatformException(code: 'INTERNAL_ERROR', message: 'no webkit');
        }
        return null;
      };

      await tester.pumpWidget(
        _host(LinuxWebKitGtkInAppWebViewWidget(
          PlatformInAppWebViewWidgetCreationParams(),
        )),
      );
      await tester.pump();

      expect(find.text('WebView Error'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a cancelled load reaches the host as CANCELLED, main frame',
        (tester) async {
      WebResourceRequest? request;
      WebResourceError? error;
      final widget = LinuxWebKitGtkInAppWebViewWidget(
        PlatformInAppWebViewWidgetCreationParams(
          onReceivedError: (_, req, err) {
            request = req;
            error = err;
          },
        ),
      );

      await tester.pumpWidget(_host(widget));
      await tester.pump();
      final viewId = (calls.firstWhere((c) => c.method == 'create').arguments
          as Map)['viewId'] as int;

      await _nativeCall('onLoadError', {
        'viewId': viewId,
        'url': 'appmsg://local/viewer/shell.html',
        'code': 302,
        'message': 'Load request cancelled',
      });
      await tester.pump();

      expect(request?.isForMainFrame, isTrue);
      expect(error?.type, WebResourceErrorType.CANCELLED);
      // The geometry anchor stays: the widget did not swap to an error panel.
      expect(find.text('WebView Error'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a web process crash reaches onRenderProcessGone',
        (tester) async {
      RenderProcessGoneDetail? detail;
      final widget = LinuxWebKitGtkInAppWebViewWidget(
        PlatformInAppWebViewWidgetCreationParams(
          onRenderProcessGone: (_, d) => detail = d,
        ),
      );

      await tester.pumpWidget(_host(widget));
      await tester.pump();
      final viewId = (calls.firstWhere((c) => c.method == 'create').arguments
          as Map)['viewId'] as int;

      await _nativeCall('onWebProcessTerminated', {
        'viewId': viewId,
        'didCrash': true,
      });

      expect(detail?.didCrash, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('removing a view asks native to destroy it once',
        (tester) async {
      await tester.pumpWidget(
        _host(LinuxWebKitGtkInAppWebViewWidget(
          PlatformInAppWebViewWidgetCreationParams(),
        )),
      );
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(calls.where((c) => c.method == 'dispose'), hasLength(1));
    });
  });
}
