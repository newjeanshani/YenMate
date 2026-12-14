import 'package:flutter/foundation.dart';

/// 기록이 실제로 어디에 저장되는지. 휴대폰 앱은 늘 [persistent]이고,
/// 웹은 브라우저가 지원하는 기능(공유 워커·OPFS·IndexedDB)에 따라 달라진다.
enum StorageMode {
  /// 기기(브라우저) 저장소에 저장하고, 여러 탭에서 열어도 안전하다.
  persistent,

  /// 저장은 되지만 탭끼리 맞춰 주지 못한다. 한 탭에서만 써야 한다.
  singleTab,

  /// 저장소를 열지 못해 메모리에만 있다. 새로 고치면 사라진다.
  memoryOnly,
}

/// DB를 연 쪽이 정한다. 화면 맨 위 안내([StorageNotice])가 이 값을 본다.
final storageMode = ValueNotifier<StorageMode>(StorageMode.persistent);
