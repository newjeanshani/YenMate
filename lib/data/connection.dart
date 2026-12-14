// 휴대폰은 앱 전용 폴더의 SQLite 파일, 웹은 브라우저 저장소를 연다.
export 'connection_native.dart' if (dart.library.js_interop) 'connection_web.dart';
