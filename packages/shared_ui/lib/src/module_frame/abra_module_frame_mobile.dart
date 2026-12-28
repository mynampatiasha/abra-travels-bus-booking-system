import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'abra_module_frame_controller.dart';

class AbraModuleFrame extends StatefulWidget {
  const AbraModuleFrame({
    required this.url,
    required this.controller,
    required this.onMessage,
    this.interactive = true,
    super.key,
  });

  final String url;
  final AbraModuleFrameController controller;
  final ValueChanged<Map<String, dynamic>> onMessage;

  /// Only needed on the web, where the browser gives clicks to the framed page.
  final bool interactive;

  @override
  State<AbraModuleFrame> createState() => _AbraModuleFrameState();
}

class _AbraModuleFrameState extends State<AbraModuleFrame> {
  WebViewController? _webView;

  @override
  void initState() {
    super.initState();
    // Tests have no WebView.
    if (WebViewPlatform.instance != null) {
      final webView = WebViewController(
        // The page may use the camera and microphone when the app may.
        onPermissionRequest: (request) => unawaited(request.grant()),
      );
      _webView = webView;
      unawaited(webView.setJavaScriptMode(JavaScriptMode.unrestricted));
      unawaited(
        webView.addJavaScriptChannel('AbraCommon', onMessageReceived: _onMessage),
      );
      final platform = webView.platform;
      if (platform is AndroidWebViewController) {
        unawaited(platform.setMediaPlaybackRequiresUserGesture(false));
      }
      unawaited(webView.loadRequest(Uri.parse(widget.url)));
    }
    widget.controller.attach(_send);
  }

  void _send(Map<String, Object?> message) {
    final text = jsonEncode(encodeModuleMessage(message));
    // Only the framed system's own page may read it, never one it moved to
    final origin = jsonEncode(Uri.parse(widget.url).origin);
    unawaited(_webView?.runJavaScript('window.postMessage($text, $origin);'));
  }

  void _onMessage(JavaScriptMessage raw) {
    final message = decodeModuleMessage(raw.message);
    if (message != null && mounted) widget.onMessage(message);
  }

  @override
  void didUpdateWidget(AbraModuleFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.detach();
      widget.controller.attach(_send);
    }
  }

  @override
  void dispose() {
    widget.controller
      ..send(const <String, Object?>{'type': 'end'})
      ..detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _webView == null
      ? const SizedBox.expand()
      : WebViewWidget(controller: _webView!);
}
