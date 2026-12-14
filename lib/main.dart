import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_update_bridge.dart';
import 'data/database.dart';
import 'state/providers.dart';
import 'ui/app.dart';
import 'ui/web_fonts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 웹은 글꼴을 앱과 같은 곳에서 받는다(Google 서버로 요청하지 않음). 첫 화면에 꼭 필요한 글꼴만
  // 기다리고 나머지는 화면을 띄운 뒤 받는다.
  if (kIsWeb) {
    final first = webFontsBeforeFirstFrame(PlatformDispatcher.instance.locale.languageCode);
    await loadWebFonts(families: first);
    unawaited(loadWebFonts(families: webFontFiles.keys.where((f) => !first.contains(f))));
    // 웹판은 Noto 글꼴을 같이 내보내므로 그 허가문도 라이선스 화면에 넣는다.
    registerWebFontLicenses();
    // 새 버전을 받아 두면(서비스 워커) 화면 맨 위에 알린다.
    connectAppUpdates();
  }
  // 기기 안의 SQLite(웹은 브라우저 저장소)를 연다. 시작할 때 예시 잔액을 저장하지 않는다.
  final db = AppDatabase.openDefault();
  runApp(
    ProviderScope(
      // 실패한 조회를 자동 재시도하지 않는다(환율 재시도 정책은 저장소가 직접 관리).
      retry: (retryCount, error) => null,
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const YenMateApp(),
    ),
  );
}
