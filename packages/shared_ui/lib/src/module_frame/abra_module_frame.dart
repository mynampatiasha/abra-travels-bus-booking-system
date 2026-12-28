/// Shows a page of another Abra system inside this app (Corporate Travels: HRM,
/// TMS, Sales & Marketing). Flutter web uses an iframe, phones a WebView. The two
/// sides talk with short JSON messages that start with "abraCommon:".
library;

export 'abra_module_frame_controller.dart';
export 'abra_module_frame_mobile.dart'
    if (dart.library.js_interop) 'abra_module_frame_web.dart';
