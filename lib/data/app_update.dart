import 'package:flutter/foundation.dart';

/// 웹판(PWA)이 새 버전을 받아 두고 적용만 기다리는지. 휴대폰 앱은 늘 false다.
/// 브라우저 쪽(web/pwa.js)이 알려 주고, 화면 맨 위 안내(UpdateNotice)가 이 값을 본다.
final appUpdateReady = ValueNotifier<bool>(false);

/// 기다리는 새 버전을 켜고 앱을 다시 연다. 웹에서는 connectAppUpdates가 정한다.
/// 화면 테스트에서는 가짜로 바꾼다.
void Function() applyAppUpdate = () {};
