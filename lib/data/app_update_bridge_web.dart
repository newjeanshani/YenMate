import 'dart:js_interop';

import 'app_update.dart';

/// web/pwa.js가 만드는 `window.yenmatePwa`.
@JS('yenmatePwa')
external _YenmatePwa? get _pwa;

extension type _YenmatePwa._(JSObject _) implements JSObject {
  external void onUpdateReady(JSFunction listener);
  external void applyUpdate();
}

/// 새 버전이 준비되면 [appUpdateReady]를 켠다. pwa.js가 없는 페이지(개발 서버 등)면 아무것도 하지 않는다.
void connectAppUpdates() {
  final pwa = _pwa;
  if (pwa == null) return;
  applyAppUpdate = () => pwa.applyUpdate();
  pwa.onUpdateReady(
    (() {
      appUpdateReady.value = true;
    }).toJS,
  );
}
