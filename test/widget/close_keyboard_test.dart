// 아이폰 숫자 키패드에는 닫기 키가 없다: iOS에서는 입력칸 밖을 톡 누르면 키보드를 내리고,
// 끌어서 스크롤할 때는 그대로 둔다. Android는 Flutter 기본(그대로 둠)을 따른다.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/ui/widgets/common.dart';

void main() {
  late FocusNode focus;
  setUp(() => focus = FocusNode());
  tearDown(() => focus.dispose());

  Future<void> pumpForm(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => CloseKeyboardOnTapOutside(child: child!),
        home: Scaffold(
          body: ListView(
            children: [
              TextField(focusNode: focus, keyboardType: TextInputType.number),
              TextButton(onPressed: () {}, child: const Text('save')),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  }

  testWidgets('iOS: 빈 곳을 톡 누르면 키보드를 내린다', (tester) async {
    await pumpForm(tester);
    await tester.tapAt(const Offset(400, 500));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS: 끌어서 스크롤할 때는 키보드를 그대로 둔다', (tester) async {
    await pumpForm(tester);
    await tester.dragFrom(const Offset(400, 500), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS: 버튼을 누르면 버튼도 눌리고 키보드도 내려간다', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => CloseKeyboardOnTapOutside(child: child!),
        home: Scaffold(
          body: Column(
            children: [
              TextField(focusNode: focus, keyboardType: TextInputType.number),
              TextButton(onPressed: () => pressed++, child: const Text('save')),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.tap(find.text('save'));
    await tester.pump();
    expect(pressed, 1);
    expect(focus.hasFocus, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android: 바깥을 눌러도 Flutter 기본대로 키보드를 둔다', (tester) async {
    await pumpForm(tester);
    await tester.tapAt(const Offset(400, 500));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
