import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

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

  /// False while a menu or dialog of this app is over the frame. The browser
  /// would otherwise give the clicks to the page underneath.
  final bool interactive;

  @override
  State<AbraModuleFrame> createState() => _AbraModuleFrameState();
}

class _AbraModuleFrameState extends State<AbraModuleFrame> {
  static int _count = 0;

  late final String _viewType = 'abra-module-frame-${_count++}';
  late final String _origin = Uri.parse(widget.url).origin;
  late final JSFunction _listener = _onMessage.toJS;
  web.HTMLIFrameElement? _frame;

  @override
  void initState() {
    super.initState();
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final frame = web.HTMLIFrameElement()
        ..src = widget.url
        // The pages use the camera, microphone, location, full screen and copy
        ..allow =
            'camera *; microphone *; geolocation *; fullscreen *; clipboard-write *'
        ..style.border = '0'
        ..style.width = '100%'
        ..style.height = '100%';
      _frame = frame;
      _applyInteractive();
      return frame;
    });
    web.window.addEventListener('message', _listener);
    widget.controller.attach(_send);
  }

  void _applyInteractive() =>
      _frame?.style.pointerEvents = widget.interactive ? 'auto' : 'none';

  /// Only ever to the framed system's own address.
  void _send(Map<String, Object?> message) => _frame?.contentWindow?.postMessage(
    encodeModuleMessage(message).toJS,
    _origin.toJS,
  );

  void _onMessage(web.MessageEvent event) {
    if (event.origin != _origin) return;
    // strictEquals: Dart's own == looks inside the object, and the browser forbids
    // that for a window of another site.
    final window = _frame?.contentWindow;
    if (window == null || !event.source.strictEquals(window).toDart) return;
    final raw = event.data;
    if (raw == null || !raw.isA<JSString>()) return;
    final message = decodeModuleMessage((raw as JSString).toDart);
    if (message != null && mounted) widget.onMessage(message);
  }

  @override
  void didUpdateWidget(AbraModuleFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.detach();
      widget.controller.attach(_send);
    }
    _applyInteractive();
  }

  @override
  void dispose() {
    widget.controller
      ..send(const <String, Object?>{'type': 'end'})
      ..detach();
    web.window.removeEventListener('message', _listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);
}
