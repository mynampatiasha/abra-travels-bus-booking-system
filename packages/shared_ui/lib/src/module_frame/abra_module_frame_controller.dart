import 'dart:convert';

/// Every message between the app and the framed page starts with this.
const String abraModuleMessagePrefix = 'abraCommon:';

String encodeModuleMessage(Map<String, Object?> message) =>
    '$abraModuleMessagePrefix${jsonEncode(message)}';

/// The message in [text], or null when it is not one of ours.
Map<String, dynamic>? decodeModuleMessage(String text) {
  if (!text.startsWith(abraModuleMessagePrefix)) return null;
  try {
    final message = jsonDecode(text.substring(abraModuleMessagePrefix.length));
    return message is Map<String, dynamic> ? message : null;
  } on FormatException {
    return null;
  }
}

/// Sends messages into an AbraModuleFrame. A message sent while no frame is
/// shown is dropped: the frame asks again when it is ready.
class AbraModuleFrameController {
  void Function(Map<String, Object?> message)? _sender;

  void attach(void Function(Map<String, Object?> message) sender) =>
      _sender = sender;

  void detach() => _sender = null;

  void send(Map<String, Object?> message) => _sender?.call(message);
}
