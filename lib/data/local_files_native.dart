import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// 내보낼 파일을 앱 임시 폴더의 export/에 쓰고 경로를 돌려준다.
/// 지난번에 내보낸 파일은 먼저 지운다(그때 공유는 이미 끝났다). 그래서 남아도 늘 한 부뿐이다.
Future<String?> writeExportFile(String fileName, Uint8List bytes, {Directory? temp}) async {
  final dir = Directory('${(temp ?? await getTemporaryDirectory()).path}/export');
  if (dir.existsSync()) await dir.delete(recursive: true);
  await dir.create(recursive: true);
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// 공유가 끝난 내보내기 사본을 지운다.
/// Android는 공유 플러그인이 공유 창을 띄우기 전에 자기 폴더로 복사해 두므로, 받는 앱이 나중에 읽어도 괜찮다.
/// 다른 기기는 받는 앱이 이 파일을 직접 읽을 수 있어 다음 내보내기 때 지운다.
Future<void> deleteExportFileAfterShare(String path) async {
  if (Platform.isAndroid) await _deleteQuietly(File(path));
}

/// 파일 고르기가 앱 임시 폴더에 복사해 넘긴 파일이면, 다 읽은 뒤 지운다. 고를 때마다 사본이 생긴다.
/// Android는 앱 캐시 폴더(cache/<무작위>/), iOS는 앱 tmp 폴더(tmp/<번들 ID>-Inbox/)에 둔다.
/// iOS의 getTemporaryDirectory()는 tmp가 아니라 Library/Caches라서 tmp를 따로 넣는다.
/// [roots] 밖의 파일(사용자 파일)은 건드리지 않는다.
Future<void> deletePickedCopy(String path, {List<Directory>? roots}) async {
  for (final dir in roots ?? [await getTemporaryDirectory(), if (Platform.isIOS) Directory.systemTemp]) {
    final root = dir.path;
    bool inside(String p) => isInsideDir(p, root) || isInsideDir(_real(p), _real(root));
    if (!inside(path)) continue;
    final file = File(path);
    await _deleteQuietly(file);
    // 사본을 넣으려고 만든 폴더가 비면 폴더도 지운다.
    final parent = file.parent;
    if (inside(parent.path) && parent.existsSync() && parent.listSync().isEmpty) {
      try {
        await parent.delete();
      } on FileSystemException {
        // 그 사이에 다른 파일이 생겼으면 그대로 둔다.
      }
    }
    return;
  }
}

/// [keep]과 같은 폴더에서 이름이 [prefix]로 시작하고 [suffix]로 끝나는 다른 파일을 지운다.
Future<void> deleteOtherCopies(String keep, {required String prefix, required String suffix}) async {
  final kept = File(keep);
  final name = kept.uri.pathSegments.last;
  if (!kept.parent.existsSync()) return;
  for (final entity in kept.parent.listSync()) {
    if (entity is! File) continue;
    final other = entity.uri.pathSegments.last;
    if (other != name && other.startsWith(prefix) && other.endsWith(suffix)) await _deleteQuietly(entity);
  }
}

/// [path]가 [dir] 폴더 안(폴더 자신은 아님)에 있는지. `..`가 섞인 경로는 밖으로 본다.
bool isInsideDir(String path, String dir) {
  final parts = path.split('/');
  if (parts.contains('..') || parts.contains('.')) return false;
  final root = dir.endsWith('/') ? dir.substring(0, dir.length - 1) : dir;
  return root.isNotEmpty && path.startsWith('$root/') && path.length > root.length + 1;
}

/// 심볼릭 링크를 푼 실제 경로(macOS의 /var → /private/var 같은 것). 없는 파일이면 그대로.
String _real(String path) {
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return path;
  }
}

Future<void> _deleteQuietly(File file) async {
  try {
    if (file.existsSync()) await file.delete();
  } on FileSystemException {
    // 지우지 못해도 기능에는 지장이 없다. 다음에 다시 지운다.
  }
}
