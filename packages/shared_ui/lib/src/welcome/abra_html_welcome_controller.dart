import 'dart:collection';

/// Sends messages from Flutter into an [AbraHtmlWelcome] page.
class AbraHtmlWelcomeController {
  void Function(Map<String, Object?> message)? _sender;
  final Queue<Map<String, Object?>> _pending = Queue<Map<String, Object?>>();

  void attach(void Function(Map<String, Object?> message) sender) {
    _sender = sender;
    while (_pending.isNotEmpty) {
      sender(_pending.removeFirst());
    }
  }

  void detach() {
    _sender = null;
  }

  void send(Map<String, Object?> message) {
    final sender = _sender;
    if (sender != null) {
      sender(message);
    } else {
      _pending.add(message);
    }
  }
}
