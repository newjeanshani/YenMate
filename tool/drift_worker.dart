// 웹에서 SQLite(WASM)를 돌리는 drift 작업자. 빌드 전 한 번 컴파일해 web/drift_worker.js로 둔다.
//   dart compile js -O4 tool/drift_worker.dart -o web/drift_worker.js
import 'package:drift/wasm.dart';

void main() => WasmDatabase.workerMainForOpen();
