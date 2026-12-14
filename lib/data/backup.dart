import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../domain/clock.dart';
import '../i18n/i18n.dart';
import 'database.dart';
import 'local_files.dart';

/// 백업에 담는 표(외래키를 따라 부모 먼저). 표가 새로 생기면 여기에 더해야 한다
/// (빠진 표가 없는지 테스트가 확인한다).
const List<String> backupTables = [
  'profile',
  'setting',
  'account',
  'fx_rate',
  'fx_fetch_state',
  'entry',
  'posting',
  'job',
  'shift',
  'break_period',
  'plan',
  'occurrence',
  'plan_match',
  'audit',
  'payslip',
  'trip',
  'budget',
  'vacation',
  'tax_free_purchase',
  'scenario',
];

enum BackupProblem { notBackup, corrupt, wrongPassword, tooNew, tooLarge, weakPassword, mismatch }

class BackupException implements Exception {
  const BackupException(this.problem, [this.detail]);

  final BackupProblem problem;

  /// 개발자용 세부 내용(화면에는 [message]).
  final String? detail;

  String get message => switch (problem) {
    BackupProblem.notBackup => tr('YenMate 백업 파일이 아니에요'),
    BackupProblem.corrupt => tr('백업 파일이 손상됐거나 잘렸어요'),
    BackupProblem.wrongPassword => tr('비밀번호가 맞지 않거나 파일이 바뀌었어요'),
    BackupProblem.tooNew => tr('더 새 버전의 앱에서 만든 백업이에요. 앱을 업데이트한 뒤 복원해 주세요'),
    BackupProblem.tooLarge => tr('백업 파일이 너무 커요'),
    BackupProblem.weakPassword => tr('비밀번호는 8자 이상으로 정해 주세요'),
    BackupProblem.mismatch => tr('복원한 기록이 백업과 달라 원래대로 되돌렸어요'),
  };

  @override
  String toString() => 'BackupException($problem${detail == null ? '' : ': $detail'})';
}

/// 비밀번호에서 키를 만드는 Argon2id 설정. 기본값은 OWASP 최소 권장(19 MiB, 2회, 병렬 1).
class KdfParams {
  const KdfParams({this.memoryKiB = 19456, this.iterations = 2, this.parallelism = 1});

  final int memoryKiB;
  final int iterations;
  final int parallelism;

  /// 열 때 받아들이는 범위. 너무 큰 값은 기기를 멈추게 할 수 있어 거절한다.
  bool get acceptable =>
      parallelism >= 1 &&
      parallelism <= 4 &&
      memoryKiB >= 8 * parallelism &&
      memoryKiB <= 65536 &&
      iterations >= 1 &&
      iterations <= 10;
}

/// 열어 본 백업(복원 전 미리보기).
class BackupContents {
  const BackupContents({
    required this.createdAt,
    required this.schemaVersion,
    required this.ledgerHash,
    required this.tables,
  });

  final DateTime createdAt;
  final int schemaVersion;

  /// 백업할 때의 원장 지문. 복원한 뒤 다시 계산한 값과 같아야 한다.
  final String ledgerHash;
  final Map<String, List<Map<String, Object?>>> tables;

  int count(String table) => tables[table]?.length ?? 0;

  /// 사용자가 만든 지갑·카드 수.
  int get wallets =>
      (tables['account'] ?? const []).where((r) => r['kind'] == 'asset' || r['kind'] == 'liability').length;
}

/// 암호로 잠근 전체 백업(Argon2id + XChaCha20-Poly1305)과 복원.
///
/// 파일: {"format":"yenmate-backup","version":1,"header":{…},"data":"…"}. header(만든 때·스키마·
/// 키 유도 설정·salt·nonce)는 암호화하지 않지만 인증 데이터(AAD)로 묶여 바꾸면 열리지 않는다.
/// 비밀번호를 잊으면 앱도 열 수 없다(복구 키 없음).
class BackupService {
  BackupService(this.db, {required this.clock, required this.ledgerHash, this.params = const KdfParams()});

  final AppDatabase db;
  final Clock clock;
  final Future<String> Function() ledgerHash;
  final KdfParams params;

  static const String format = 'yenmate-backup';
  static const int maxBytes = 64 * 1024 * 1024;
  static const int minPasswordLength = 8;

  static final _aead = Xchacha20.poly1305Aead();

  static List<int> _random(int n) {
    final r = Random.secure();
    return [for (var i = 0; i < n; i++) r.nextInt(256)];
  }

  /// 비밀번호와 salt에서 32바이트 키를 만든다. tool/kdf_bench.dart가 웹에서 걸리는 시간을 잴 때도 쓴다.
  static Future<SecretKey> deriveKey(String password, List<int> salt, KdfParams p) => Argon2id(
    parallelism: p.parallelism,
    memory: p.memoryKiB,
    iterations: p.iterations,
    hashLength: 32,
  ).deriveKeyFromPassword(password: password, nonce: salt);

  /// 지금 기록 전체를 [password]로 잠근 백업 파일 내용.
  Future<Uint8List> create(String password) async {
    if (password.length < minPasswordLength) throw const BackupException(BackupProblem.weakPassword);
    final tables = <String, List<Map<String, Object?>>>{};
    for (final t in backupTables) {
      tables[t] = [for (final r in await db.query('SELECT * FROM $t ORDER BY rowid')) Map.of(r.data)];
    }
    final payload = {
      'schemaVersion': db.schemaVersion,
      'ledgerHash': await ledgerHash(),
      'counts': {for (final e in tables.entries) e.key: e.value.length},
      'tables': tables,
    };
    final salt = _random(16);
    final nonce = _random(24);
    final header = {
      'createdAt': DateTime.fromMillisecondsSinceEpoch(clock.nowMs(), isUtc: true).toIso8601String(),
      'schemaVersion': db.schemaVersion,
      'kdf': {
        'name': 'argon2id',
        'memoryKiB': params.memoryKiB,
        'iterations': params.iterations,
        'parallelism': params.parallelism,
        'salt': base64Encode(salt),
      },
      'cipher': {'name': 'xchacha20-poly1305', 'nonce': base64Encode(nonce)},
    };
    final box = await _aead.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: await deriveKey(password, salt, params),
      nonce: nonce,
      aad: utf8.encode(jsonEncode(header)),
    );
    final envelope = {
      'format': format,
      'version': 1,
      'header': header,
      'data': base64Encode([...box.cipherText, ...box.mac.bytes]),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
  }

  /// 백업을 열어 검사한다. 지금 기록은 건드리지 않는다.
  Future<BackupContents> open(Uint8List bytes, String password) async {
    if (bytes.length > maxBytes) throw const BackupException(BackupProblem.tooLarge);
    final Object? envelope;
    try {
      envelope = jsonDecode(utf8.decode(bytes));
    } on FormatException catch (e) {
      throw BackupException(_looksLikeBackup(bytes) ? BackupProblem.corrupt : BackupProblem.notBackup, '$e');
    }
    if (envelope is! Map<String, Object?> || envelope['format'] != format) {
      throw const BackupException(BackupProblem.notBackup);
    }
    if (envelope['version'] != 1) throw const BackupException(BackupProblem.tooNew, 'format version');
    final header = envelope['header'];
    final data = envelope['data'];
    if (header is! Map<String, Object?> || data is! String) throw const BackupException(BackupProblem.corrupt);
    final schema = header['schemaVersion'];
    final kdf = header['kdf'];
    final cipher = header['cipher'];
    if (schema is! int || kdf is! Map<String, Object?> || cipher is! Map<String, Object?>) {
      throw const BackupException(BackupProblem.corrupt, 'header');
    }
    if (schema > db.schemaVersion) throw const BackupException(BackupProblem.tooNew);
    if (kdf['name'] != 'argon2id' || cipher['name'] != 'xchacha20-poly1305') {
      throw const BackupException(BackupProblem.corrupt, 'algorithm');
    }
    final memory = kdf['memoryKiB'];
    final iterations = kdf['iterations'];
    final parallelism = kdf['parallelism'];
    if (memory is! int || iterations is! int || parallelism is! int) {
      throw const BackupException(BackupProblem.corrupt, 'kdf');
    }
    final p = KdfParams(memoryKiB: memory, iterations: iterations, parallelism: parallelism);
    if (!p.acceptable) throw const BackupException(BackupProblem.corrupt, 'kdf range');
    final List<int> salt;
    final List<int> nonce;
    final List<int> sealed;
    try {
      salt = base64Decode(kdf['salt']! as String);
      nonce = base64Decode(cipher['nonce']! as String);
      sealed = base64Decode(data);
    } on Object catch (e) {
      throw BackupException(BackupProblem.corrupt, '$e');
    }
    if (salt.length != 16 || nonce.length != 24 || sealed.length < 16) {
      throw const BackupException(BackupProblem.corrupt, 'lengths');
    }

    final List<int> clear;
    try {
      clear = await _aead.decrypt(
        SecretBox(sealed.sublist(0, sealed.length - 16), nonce: nonce, mac: Mac(sealed.sublist(sealed.length - 16))),
        secretKey: await deriveKey(password, salt, p),
        aad: utf8.encode(jsonEncode(header)),
      );
    } on SecretBoxAuthenticationError {
      throw const BackupException(BackupProblem.wrongPassword);
    }

    final Object? payload;
    try {
      payload = jsonDecode(utf8.decode(clear));
    } on FormatException catch (e) {
      throw BackupException(BackupProblem.corrupt, '$e');
    }
    if (payload is! Map<String, Object?> || payload['schemaVersion'] != schema) {
      throw const BackupException(BackupProblem.corrupt, 'payload');
    }
    final hash = payload['ledgerHash'];
    final rawTables = payload['tables'];
    final counts = payload['counts'];
    if (hash is! String || rawTables is! Map<String, Object?> || counts is! Map<String, Object?>) {
      throw const BackupException(BackupProblem.corrupt, 'payload fields');
    }
    final tables = <String, List<Map<String, Object?>>>{};
    for (final e in rawTables.entries) {
      if (!backupTables.contains(e.key)) throw BackupException(BackupProblem.corrupt, 'table ${e.key}');
      final rows = e.value;
      if (rows is! List || counts[e.key] != rows.length) {
        throw BackupException(BackupProblem.corrupt, 'rows ${e.key}');
      }
      tables[e.key] = [
        for (final row in rows)
          if (row is Map<String, Object?> && row.values.every((v) => v == null || v is int || v is String))
            row
          else
            throw BackupException(BackupProblem.corrupt, 'row ${e.key}'),
      ];
    }
    final createdAt = DateTime.tryParse('${header['createdAt']}');
    if (createdAt == null) throw const BackupException(BackupProblem.corrupt, 'createdAt');
    return BackupContents(createdAt: createdAt, schemaVersion: schema, ledgerHash: hash, tables: tables);
  }

  static bool _looksLikeBackup(Uint8List bytes) {
    final head = utf8.decode(bytes.take(200).toList(), allowMalformed: true);
    return head.contains('"format"') && head.contains(format);
  }

  /// 지금 기록을 [contents]로 바꾼다. 하나라도 맞지 않으면 아무것도 바꾸지 않는다(한 트랜잭션).
  /// 모바일·데스크톱은 바꾸기 전 DB를 옆에 복사해 두고 그 경로를 돌려준다.
  Future<String?> restore(BackupContents contents) async {
    final kept = await db.copyBeside('$_keptTag${clock.nowMs()}.bak');
    await db.transaction(() async {
      await db.exec('PRAGMA defer_foreign_keys = ON');
      // 원장은 지울 수 없게 막아 두었으므로, 통째로 바꾸는 동안에만 삭제 금지 트리거를 내린다.
      final guards = [
        for (final r in await db.query("SELECT name, sql FROM sqlite_master WHERE type = 'trigger'"))
          if (r.read<String>('sql').toUpperCase().contains(' DELETE ON '))
            (r.read<String>('name'), r.read<String>('sql')),
      ];
      for (final (name, _) in guards) {
        await db.exec('DROP TRIGGER "$name"');
      }
      for (final t in backupTables.reversed) {
        await db.exec('DELETE FROM $t');
      }
      for (final (_, sql) in guards) {
        await db.exec(sql);
      }
      for (final t in backupTables) {
        final columns = {
          for (final r in await db.query("SELECT name FROM pragma_table_info('$t')")) r.read<String>('name'),
        };
        for (final row in contents.tables[t] ?? const <Map<String, Object?>>[]) {
          final names = row.keys.toList();
          if (names.isEmpty || !columns.containsAll(names)) {
            throw BackupException(BackupProblem.corrupt, 'columns $t');
          }
          await db.exec(
            'INSERT INTO $t (${names.map((n) => '"$n"').join(', ')}) VALUES (${List.filled(names.length, '?').join(', ')})',
            [for (final n in names) row[n]],
          );
        }
        final n = await db.queryOne('SELECT COUNT(*) AS c FROM $t');
        if (n!.read<int>('c') != contents.count(t)) throw BackupException(BackupProblem.mismatch, 'count $t');
      }
      await db.checkIntegrity();
      if (await ledgerHash() != contents.ledgerHash) {
        throw const BackupException(BackupProblem.mismatch, 'ledger hash');
      }
    });
    // 복원 전 사본은 가장 최근 한 부만 둔다(화면 안내도 "한 부"). 지난 복원 때 남긴 것은 지운다.
    if (kept != null) {
      final name = kept.split('/').last;
      final prefix = name.substring(0, name.lastIndexOf(_keptTag) + _keptTag.length);
      await deleteOtherCopies(kept, prefix: prefix, suffix: '.bak');
    }
    return kept;
  }
}

/// 복원 전 사본 이름에 붙는 표시(`yenmate.sqlite.before-restore-<ms>.bak`).
const _keptTag = 'before-restore-';
