import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'abra_html_welcome_controller.dart';

class AbraHtmlWelcome extends StatefulWidget {
  const AbraHtmlWelcome({
    required this.asset,
    required this.onSignIn,
    this.onSkip,
    this.controller,
    this.onMessage,
    super.key,
  });

  /// Flutter asset key, e.g. 'assets/images/admin_welcome.html'.
  final String asset;
  final VoidCallback onSignIn;

  /// Signs in when not given.
  final VoidCallback? onSkip;
  final AbraHtmlWelcomeController? controller;
  final ValueChanged<Map<String, dynamic>>? onMessage;

  @override
  State<AbraHtmlWelcome> createState() => _AbraHtmlWelcomeState();
}

class _AbraHtmlWelcomeState extends State<AbraHtmlWelcome> {
  WebViewController? _controller;

  @override
  void initState() {
    super.initState();
    try {
      if (WebViewPlatform.instance != null) {
        _controller = WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(const Color(0xFF071A3F))
          ..addJavaScriptChannel('AbraBridge', onMessageReceived: _onMessage)
          ..loadFlutterAsset(widget.asset);
        // Lets the welcome page's silent video start by itself on Android
        final platform = _controller!.platform;
        if (platform is AndroidWebViewController) {
          unawaited(platform.setMediaPlaybackRequiresUserGesture(false));
        }
      }
    } catch (_) {}
    widget.controller?.attach(_sendToWebView);
  }

  void _sendToWebView(Map<String, Object?> message) {
    final ctrl = _controller;
    if (ctrl == null) return;
    final payload = jsonEncode(message);
    unawaited(
      ctrl.runJavaScript(
        'window.__abraReceive && window.__abraReceive($payload);',
      ),
    );
  }

  void _onMessage(JavaScriptMessage message) {
    try {
      final data = jsonDecode(message.message) as Map<String, dynamic>;
      if (data['type'] != 'abra_welcome') return;
      if (data['action'] == 'signin') widget.onSignIn();
      if (data['action'] == 'skip') (widget.onSkip ?? widget.onSignIn)();
      widget.onMessage?.call(data);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant AbraHtmlWelcome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.detach();
      widget.controller?.attach(_sendToWebView);
    }
  }

  @override
  void dispose() {
    widget.controller?.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF071A3F),
    body: _controller != null
        ? WebViewWidget(controller: _controller!)
        : const SizedBox.shrink(),
  );
}
