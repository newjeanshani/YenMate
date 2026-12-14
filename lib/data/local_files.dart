// 앱이 잠깐 만든 파일(내보내기 사본, 파일 고르기가 만든 사본, 복원 전 사본) 정리.
// 웹은 이런 파일이 없어 아무것도 하지 않는다.
export 'local_files_native.dart' if (dart.library.js_interop) 'local_files_web.dart';
