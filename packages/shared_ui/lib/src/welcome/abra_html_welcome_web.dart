import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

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
  final VoidCallback? onSkip;
  final AbraHtmlWelcomeController? controller;
  final ValueChanged<Map<String, dynamic>>? onMessage;

  @override
  State<AbraHtmlWelcome> createState() => _AbraHtmlWelcomeState();
}

class _AbraHtmlWelcomeState extends State<AbraHtmlWelcome> {
  static final Set<String> _registered = <String>{};
  static final Map<String, web.HTMLIFrameElement> _iframes =
      <String, web.HTMLIFrameElement>{};
  late final String _viewType = 'abra-welcome-${widget.asset}';
  late final JSFunction _listener = _onMessage.toJS;

  @override
  void initState() {
    super.initState();
    if (_registered.add(_viewType)) {
      ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
        final frame = web.HTMLIFrameElement()
          ..src = ui_web.assetManager.getAssetUrl(widget.asset)
          ..style.border = '0'
          ..style.width = '100%'
          ..style.height = '100%';
        _iframes[_viewType] = frame;
        return frame;
      });
    }
    web.window.addEventListener('message', _listener);
    widget.controller?.attach(_sendToIframe);
  }

  void _sendToIframe(Map<String, Object?> message) {
    final target = _iframes[_viewType]?.contentWindow;
    if (target == null) return;
    final origin = web.window.location.origin;
    target.postMessage(jsonEncode(message).toJS, origin.toJS);
  }

  void _onMessage(web.MessageEvent event) {
    try {
      final expectedOrigin = web.window.location.origin;
      if (event.origin != expectedOrigin) return;
      final iframeWindow = _iframes[_viewType]?.contentWindow;
      if (iframeWindow != null && event.source != iframeWindow) return;

      final raw = event.data;
      if (raw == null || !raw.isA<JSString>()) return;
      final data = jsonDecode((raw as JSString).toDart) as Map<String, dynamic>;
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
      widget.controller?.attach(_sendToIframe);
    }
  }

  @override
  void dispose() {
    widget.controller?.detach();
    web.window.removeEventListener('message', _listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF071A3F),
    body: HtmlElementView(viewType: _viewType),
  );
}
