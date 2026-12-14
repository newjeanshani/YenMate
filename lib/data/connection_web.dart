import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:drift/wasm.dart';

import 'storage_mode.dart';

const _name = 'yenmate';

/// 한 단계(작업자 확인, 한 방식 열기)를 기다리는 최대 시간. 처음 열 때는 sqlite3.wasm(약 0.7MB)도
/// 받아야 하니 느린 회선을 생각해 넉넉히 둔다.
const _stepTimeout = Duration(seconds: 30);

/// 브라우저가 어떤 저장 방식을 쓸 수 있는지 작업자(worker)에게 물어본다. 매번 새 작업자를 띄운다.
Future<WasmProbeResult> _probe() => WasmDatabase.probe(
  sqlite3Uri: Uri.parse('sqlite3.wasm'),
  driftWorkerUri: Uri.parse('drift_worker.js'),
  databaseName: _name,
).timeout(_stepTimeout);

/// 브라우저 저장소를 연다.
///
/// drift가 가장 좋다고 고른 방식도 이 브라우저에서 실제로는 열리지 않을 수 있다(예: 공유 워커가
/// sqlite3.wasm을 받아 오지 못하는 환경). 그 실패는 처음 DB를 열 때(첫 조회) 드러나므로, 첫
/// [QueryExecutor.ensureOpen]에서 방식을 하나씩 실제로 열어 보고 되는 것을 쓴다.
QueryExecutor openAppConnection() => _BrowserStorageExecutor();

class _BrowserStorageExecutor extends QueryExecutor {
  late QueryExecutor _delegate;
  Future<void>? _opening;

  @override
  SqlDialect get dialect => SqlDialect.sqlite;

  @override
  Future<bool> ensureOpen(QueryExecutorUser user) async {
    await (_opening ??= _openFirstWorking(user));
    return _delegate.ensureOpen(user);
  }

  /// 이미 저장된 기록이 있으면 그 저장소를 쓰는 방식만 시도한다. 빈 저장소를 새로 열면 기록이
  /// 사라진 것처럼 보이기 때문이다. 처음 쓰는 브라우저에서 어느 방식도 안 될 때만 메모리에 두고
  /// [storageMode]로 화면에 알린다.
  Future<void> _openFirstWorking(QueryExecutorUser user) async {
    var probed = await _probe();
    final existing = {
      for (final (api, name) in probed.existingDatabases)
        if (name == _name) api,
    };
    // 열거형 순서가 drift의 선호 순서다.
    final candidates = [
      for (final implementation in WasmStorageImplementation.values)
        if (implementation != WasmStorageImplementation.inMemory &&
            probed.availableStorages.contains(implementation) &&
            (existing.isEmpty || existing.contains(implementation.storageApi)))
          implementation,
    ];
    Object? lastError;
    for (final implementation in candidates) {
      QueryExecutor? executor;
      try {
        executor = (await probed.open(implementation, _name).timeout(_stepTimeout)).executor;
        await executor.ensureOpen(user).timeout(_stepTimeout);
        _delegate = executor;
        debugPrint('YenMate storage: ${implementation.name} (missing: ${probed.missingFeatures.map((f) => f.name)})');
        storageMode.value = implementation == WasmStorageImplementation.unsafeIndexedDb
            ? StorageMode.singleTab
            : StorageMode.persistent;
        return;
      } on Object catch (error) {
        lastError = error;
        debugPrint('YenMate storage: ${implementation.name} failed: $error');
        try {
          // 답하지 않는 연결은 닫기도 끝나지 않을 수 있어 잠깐만 기다린다.
          await executor?.close().timeout(const Duration(seconds: 2));
        } on Object {
          // 열지 못한 연결이라 닫다가 나는 오류는 무시한다.
        }
        // 실패한 시도가 작업자를 붙잡고 있을 수 있다(OPFS 방식과 탭 하나 방식은 같은 작업자를 쓴다).
        // 그대로 다음 방식을 맡기면 같이 멈추므로 새 작업자로 다시 확인한 뒤 연다.
        try {
          probed = await _probe();
        } on Object catch (error) {
          lastError = error;
          break;
        }
      }
    }
    if (existing.isNotEmpty) {
      // 저장된 기록을 열지 못했다. 빈 저장소로 갈아타지 않고 오류를 그대로 보인다.
      throw StateError('browser storage could not be opened: $lastError');
    }
    final memory = (await probed.open(WasmStorageImplementation.inMemory, _name)).executor;
    await memory.ensureOpen(user);
    _delegate = memory;
    debugPrint('YenMate storage: memory only (missing: ${probed.missingFeatures.map((f) => f.name)})');
    storageMode.value = StorageMode.memoryOnly;
  }

  @override
  QueryExecutor beginExclusive() => _delegate.beginExclusive();

  @override
  TransactionExecutor beginTransaction() => _delegate.beginTransaction();

  @override
  Future<void> runBatched(BatchedStatements statements) => _delegate.runBatched(statements);

  @override
  Future<void> runCustom(String statement, [List<Object?>? args]) => _delegate.runCustom(statement, args);

  @override
  Future<int> runDelete(String statement, List<Object?> args) => _delegate.runDelete(statement, args);

  @override
  Future<int> runInsert(String statement, List<Object?> args) => _delegate.runInsert(statement, args);

  @override
  Future<List<Map<String, Object?>>> runSelect(String statement, List<Object?> args) =>
      _delegate.runSelect(statement, args);

  @override
  Future<int> runUpdate(String statement, List<Object?> args) => _delegate.runUpdate(statement, args);

  @override
  Future<void> close() async {
    final opening = _opening;
    if (opening == null) return;
    try {
      await opening;
    } on Object {
      return; // 열지 못했으면 닫을 것도 없다.
    }
    await _delegate.close();
  }
}
