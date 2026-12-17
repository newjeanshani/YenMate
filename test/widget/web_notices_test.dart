import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/app_update.dart';
import 'package:yenmate/data/storage_mode.dart';
import 'package:yenmate/ui/widgets/storage_notice.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

void main() {
  testWidgets('새 버전 안내: 준비되면 첫 화면부터 맨 위에 나오고, 지금 적용을 누르면 적용을 요청한다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final realApply = applyAppUpdate;
    addTearDown(() {
      appUpdateReady.value = false;
      applyAppUpdate = realApply;
    });
    var applied = 0;
    applyAppUpdate = () => applied++;
    await pumpApp(tester, db);
    expect(byKey('update-ready'), findsNothing);

    appUpdateReady.value = true;
    await tester.pumpAndSettle();
    expect(find.text('새 버전이 준비됐어요'), findsOneWidget);
    // 안내 아래에서 시작 화면은 그대로 쓸 수 있다.
    expect(byKey('onboarding-restore'), findsOneWidget);
    expect(tester.getTopLeft(byKey('update-ready')).dy, lessThan(tester.getTopLeft(byKey('onboarding-restore')).dy));

    await tester.tap(byKey('update-apply'));
    await tester.pump();
    expect(applied, 1);
  });

  testWidgets('새 버전 안내: 나중에를 누르면 숨기고, 저장소 안내와 함께 나와도 둘 다 보인다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    addTearDown(() {
      appUpdateReady.value = false;
      storageMode.value = StorageMode.persistent;
    });
    appUpdateReady.value = true;
    storageMode.value = StorageMode.singleTab;
    await pumpApp(tester, db);

    expect(byKey('update-ready'), findsOneWidget);
    expect(byKey('storage-single-tab'), findsOneWidget);
    expect(
      tester.getBottomLeft(byKey('update-ready')).dy,
      lessThanOrEqualTo(tester.getTopLeft(byKey('storage-single-tab')).dy),
    );

    await tapAndSettle(tester, byKey('update-later'));
    expect(byKey('update-ready'), findsNothing);
    expect(byKey('storage-single-tab'), findsOneWidget);
    expect(byKey('onboarding-restore'), findsOneWidget);
  });

  testWidgets('웹판: 시작 화면과 백업 화면에 브라우저 저장소의 한계를 적는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    addTearDown(() => debugShowWebStorageNotes = false);
    debugShowWebStorageNotes = true;
    await pumpApp(tester, db);

    expect(byKey('onboarding-web-storage'), findsOneWidget);
    expect(find.text('이 브라우저에만 저장돼요. 사이트 데이터를 지우면 기록도 사라져요.'), findsOneWidget);
    expect(find.text('이 기기에만 저장돼요. 앱을 지우면 기록도 사라져요.'), findsNothing);
    // 자세한 저장 방식은 접어 두고, 펼치면 동기화·백업·환율 요청 범위를 알린다.
    await tapAndSettle(tester, byKey('onboarding-storage-more'));
    expect(find.text('가입 없이 쓰고, 다른 기기와 자동으로 맞춰지지 않아요. 가끔 백업해 주세요. 환율을 받을 때는 통화와 날짜만 보내요.'), findsOneWidget);

    await tapAndSettle(tester, byKey('onboarding-restore'));
    expect(byKey('backup-web-storage'), findsOneWidget);
    expect(find.text('웹판 기록은 이 브라우저 안에만 있어요'), findsOneWidget);
  });

  testWidgets('휴대폰 앱: 웹판 안내를 그리지 않는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await pumpApp(tester, db);

    expect(find.text('이 기기에만 저장돼요. 앱을 지우면 기록도 사라져요.'), findsOneWidget);
    expect(byKey('onboarding-web-storage'), findsNothing);
    await tapAndSettle(tester, byKey('onboarding-restore'));
    expect(byKey('backup-web-storage'), findsNothing);
  });
}
