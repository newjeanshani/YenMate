// 기록을 여는 동안의 도는 표시: 휴대폰은 금방 열리면 아예 보이지 않고, 웹은 바로 보인다.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/ui/app.dart';

void main() {
  final spinner = find.byKey(const ValueKey('startup-wait'));

  testWidgets('기다리는 시간이 지나기 전에는 아무것도 그리지 않고, 지나면 도는 표시만 보인다', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StartupWait(delay: Duration(milliseconds: 500))),
      ),
    );
    expect(spinner, findsNothing);
    await tester.pump(const Duration(milliseconds: 499));
    expect(spinner, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(spinner, findsOneWidget);
    expect(find.byType(Text), findsNothing, reason: '언어를 아직 모르니 글자를 쓰지 않는다');
  });

  testWidgets('기다리는 시간이 0이면(웹) 첫 화면부터 보인다', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StartupWait(delay: Duration.zero)),
      ),
    );
    expect(spinner, findsOneWidget);
  });

  testWidgets('그 전에 기록이 열려 화면이 바뀌면 남은 타이머 없이 끝난다', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StartupWait(delay: Duration(milliseconds: 500))),
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox.shrink())));
    await tester.pump(const Duration(seconds: 1));
    expect(spinner, findsNothing);
  });
}
