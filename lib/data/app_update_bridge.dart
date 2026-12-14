// 웹판(PWA) 새 버전 소식을 브라우저(web/pwa.js)에서 받아 [appUpdateReady]에 넣는다.
// 휴대폰 앱은 스토어가 업데이트를 맡으므로 아무것도 하지 않는다.
export 'app_update_bridge_native.dart' if (dart.library.js_interop) 'app_update_bridge_web.dart';
