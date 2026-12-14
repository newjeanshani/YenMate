import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_selector/file_selector.dart' as fs;
import 'package:share_plus/share_plus.dart';

import 'local_files.dart';

/// 고른 파일(이름과 내용).
class PickedFile {
  const PickedFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

class FileTooLarge implements Exception {
  const FileTooLarge(this.bytes);

  final int bytes;
}

/// 파일 내보내기·가져오기. 사용자가 고른 곳으로만 내보내고, 앱이 몰래 올리지 않는다.
/// 테스트에서는 가짜로 바꾼다.
abstract class FileGateway {
  /// 공유 시트(웹은 내려받기)로 내보낸다. 사용자가 닫았으면 false.
  /// [origin]은 누른 버튼의 화면 위치. iPad는 공유 창을 그 버튼에 붙은 말풍선으로 띄운다(없으면 화면 가운데).
  Future<bool> export({required String fileName, required Uint8List bytes, required String mimeType, Rect? origin});

  /// 파일 하나를 고른다. 취소하면 null. [maxBytes]보다 크면 [FileTooLarge].
  Future<PickedFile?> pick({required int maxBytes});
}

class PlatformFileGateway implements FileGateway {
  const PlatformFileGateway();

  @override
  Future<bool> export({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    Rect? origin,
  }) async {
    // 기기에서는 앱 임시 폴더에 직접 써서 넘긴다. 내용만 넘기면 공유 플러그인이 임시 폴더에
    // 사본을 만들고 지우지 않아, 백업할 때마다 사본이 쌓인다. 웹은 바로 내려받는다(path == null).
    final path = await writeExportFile(fileName, bytes);
    final file = path == null
        ? XFile.fromData(bytes, mimeType: mimeType, name: fileName)
        : XFile(path, mimeType: mimeType, name: fileName);
    try {
      final result = await SharePlus.instance.share(
        ShareParams(files: [file], fileNameOverrides: [fileName], sharePositionOrigin: origin),
      );
      return result.status != ShareResultStatus.dismissed;
    } finally {
      if (path != null) await deleteExportFileAfterShare(path);
    }
  }

  @override
  Future<PickedFile?> pick({required int maxBytes}) async {
    final file = await fs.openFile();
    if (file == null) return null;
    try {
      final size = await file.length();
      if (size > maxBytes) throw FileTooLarge(size);
      return PickedFile(file.name, await file.readAsBytes());
    } finally {
      // 파일 고르기는 고른 파일을 앱 임시 폴더에 복사해 넘긴다(Android, iOS). 다 읽었으니 그 사본은 지운다.
      if (file.path.isNotEmpty) await deletePickedCopy(file.path);
    }
  }
}
