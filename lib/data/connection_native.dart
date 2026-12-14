import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

/// 앱 전용 디렉터리(Application Support)의 yenmate.sqlite.
/// 이 폴더는 클라우드 자동 백업에서 빠진다(Android allowBackup=false, iOS AppDelegate).
QueryExecutor openAppConnection() => driftDatabase(
  name: 'yenmate',
  native: const DriftNativeOptions(databaseDirectory: getApplicationSupportDirectory),
);
