// 앱이 잠깐 만든 파일 정리: 내보내기 사본은 한 부만, 파일 고르기 사본은 읽은 뒤 지우고,
// 앱 임시 폴더 밖의 파일은 절대 지우지 않는다.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/local_files_native.dart';

void main() {
  late Directory base;
  late Directory temp;
  setUp(() {
    base = Directory.systemTemp.createTempSync('yenmate_files_');
    temp = Directory('${base.path}/cache')..createSync();
  });
  tearDown(() => base.deleteSync(recursive: true));

  test('앱 임시 폴더 안인지: 폴더 자신, 이름이 비슷한 옆 폴더, ..로 빠져나가는 경로는 밖으로 본다', () {
    expect(isInsideDir('/data/app/cache/1f2e/backup.bin', '/data/app/cache'), isTrue);
    expect(isInsideDir('/data/app/cache/backup.bin', '/data/app/cache/'), isTrue);
    expect(isInsideDir('/data/app/cache', '/data/app/cache'), isFalse);
    expect(isInsideDir('/data/app/cache/', '/data/app/cache'), isFalse);
    expect(isInsideDir('/data/app/cache2/backup.bin', '/data/app/cache'), isFalse);
    expect(isInsideDir('/data/app/cache/../files/yenmate.sqlite', '/data/app/cache'), isFalse);
    expect(isInsideDir('/storage/Download/backup.yenmate', '/data/app/cache'), isFalse);
    expect(isInsideDir('/x', ''), isFalse);
  });

  test('내보내기 사본은 늘 한 부: 새로 내보내면 지난번 파일을 지운다', () async {
    final first = await writeExportFile('yenmate-backup-2027-04-19.yenmate', Uint8List.fromList([1, 2, 3]), temp: temp);
    expect(File(first!).readAsBytesSync(), [1, 2, 3]);
    expect(first, startsWith('${temp.path}/export/'));

    final second = await writeExportFile('yenmate-2027-04.csv', Uint8List.fromList([4]), temp: temp);
    expect(File(first).existsSync(), isFalse);
    expect(File(second!).readAsBytesSync(), [4]);
    expect(Directory('${temp.path}/export').listSync(), hasLength(1));
  });

  test('파일 고르기 사본은 지우고 빈 폴더도 치운다. 앱 임시 폴더 밖의 파일은 그대로 둔다', () async {
    final copyDir = Directory('${temp.path}/9d4a93a7')..createSync();
    final copy = File('${copyDir.path}/yenmate-backup.bin')..writeAsBytesSync([1]);
    final keepBeside = File('${temp.path}/other.txt')..writeAsStringSync('x');
    await deletePickedCopy(copy.path, roots: [temp]);
    expect(copy.existsSync(), isFalse);
    expect(copyDir.existsSync(), isFalse, reason: '사본만 들어 있던 폴더');
    expect(keepBeside.existsSync(), isTrue);
    expect(temp.existsSync(), isTrue, reason: '앱 임시 폴더 자체는 지우지 않는다');

    final userFile = File('${base.path}/Download/yenmate-backup.yenmate')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1]);
    await deletePickedCopy(userFile.path, roots: [temp]);
    expect(userFile.existsSync(), isTrue, reason: '사용자가 고른 원본');

    final sneaky = '${temp.path}/../Download/yenmate-backup.yenmate';
    await deletePickedCopy(sneaky, roots: [temp]);
    expect(userFile.existsSync(), isTrue, reason: '..로 앱 임시 폴더를 빠져나가는 경로');
  });

  test('iOS처럼 사본이 두 번째 임시 폴더(tmp/<번들 ID>-Inbox)에 있어도 지운다', () async {
    // iOS: getTemporaryDirectory()는 Library/Caches, 파일 고르기 사본은 tmp/app.yenmate-Inbox/.
    final caches = Directory('${base.path}/Library/Caches')..createSync(recursive: true);
    final tmp = Directory('${base.path}/tmp')..createSync();
    final inbox = Directory('${tmp.path}/app.yenmate-Inbox')..createSync();
    final copy = File('${inbox.path}/yenmate-backup-2027-04-19.yenmate')..writeAsBytesSync([1]);

    await deletePickedCopy(copy.path, roots: [caches]);
    expect(copy.existsSync(), isTrue, reason: 'Caches만 보면 tmp 안의 사본을 못 찾는다');

    await deletePickedCopy(copy.path, roots: [caches, tmp]);
    expect(copy.existsSync(), isFalse);
    expect(inbox.existsSync(), isFalse, reason: '비었으니 Inbox 폴더도 치운다');
    expect(tmp.existsSync(), isTrue);
  });

  test('같은 이름 규칙의 다른 사본만 지우고, 남길 파일과 다른 파일은 둔다', () async {
    final db = File('${base.path}/yenmate.sqlite')..writeAsStringSync('db');
    final old = File('${db.path}.before-restore-1.bak')..writeAsStringSync('old');
    final keep = File('${db.path}.before-restore-2.bak')..writeAsStringSync('new');
    final migration = File('${db.path}.v1.bak')..writeAsStringSync('v1');
    await deleteOtherCopies(keep.path, prefix: 'yenmate.sqlite.before-restore-', suffix: '.bak');
    expect(old.existsSync(), isFalse);
    expect(keep.existsSync(), isTrue);
    expect(db.existsSync(), isTrue);
    expect(migration.existsSync(), isTrue);
  });
}
