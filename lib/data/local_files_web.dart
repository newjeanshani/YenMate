import 'dart:typed_data';

/// 웹은 파일을 바로 내려받으므로 따로 쓰지 않는다.
Future<String?> writeExportFile(String fileName, Uint8List bytes) async => null;

Future<void> deleteExportFileAfterShare(String path) async {}

Future<void> deletePickedCopy(String path) async {}

Future<void> deleteOtherCopies(String keep, {required String prefix, required String suffix}) async {}
