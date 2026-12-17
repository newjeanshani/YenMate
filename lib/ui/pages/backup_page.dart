import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/backup.dart';
import '../../data/file_gateway.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../i18n.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import '../widgets/storage_notice.dart';

void openBackupPage(BuildContext context) => openPage<void>(context, (_) => const BackupPage());

/// 백업 파일 이름(만든 날짜).
String backupFileName(DateTime utc) {
  final t = utc.toUtc().add(const Duration(hours: 9));
  String two(int v) => v.toString().padLeft(2, '0');
  return 'yenmate-backup-${t.year}-${two(t.month)}-${two(t.day)}.yenmate';
}

/// 고른 파일을 보여 줄 이름(확장자를 뺌). Android 파일 고르기는 모르는 확장자를 .bin으로 바꿔 넘겨,
/// 그대로 보이면 다른 파일을 고른 것처럼 보인다.
String shownFileName(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/// 백업 만들기·복원. 파일은 사용자가 고른 곳에만 저장되고, 비밀번호 없이는 열 수 없다.
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  String? _busy;
  String? _busyNote;

  /// 진행 중 안내. [note]는 키를 만드느라 몇 초 걸리는 단계에서만 붙인다(웹은 3~6초).
  void _setBusy(String? title, {String? note}) => setState(() {
    _busy = title;
    _busyNote = note;
  });

  Future<void> _create(Rect? origin) async {
    final password = await showDialog<String>(context: context, builder: (_) => const _NewPasswordDialog());
    if (password == null || !mounted) return;
    _setBusy(tr('백업 파일을 만드는 중이에요'), note: tr('비밀번호로 잠그는 데 몇 초 걸릴 수 있어요'));
    try {
      final bytes = await ref.read(backupServiceProvider).create(password);
      final saved = await ref
          .read(fileGatewayProvider)
          .export(
            fileName: backupFileName(ref.read(clockProvider).nowUtc()),
            bytes: bytes,
            mimeType: 'application/octet-stream',
            origin: origin,
          );
      if (!mounted) return;
      showMessage(context, saved ? tr('백업 파일을 만들었어요. 비밀번호는 따로 적어 두세요.') : tr('백업 저장을 그만뒀어요'));
    } on BackupException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, tr('백업 파일을 만들지 못했어요. 잠시 뒤 다시 해 주세요.'));
    } finally {
      if (mounted) _setBusy(null);
    }
  }

  Future<void> _restore() async {
    final PickedFile? file;
    try {
      file = await ref.read(fileGatewayProvider).pick(maxBytes: BackupService.maxBytes);
    } on FileTooLarge {
      if (mounted) showMessage(context, tr('백업 파일이 너무 커요'));
      return;
    } catch (_) {
      if (mounted) showMessage(context, tr('파일을 열지 못했어요'));
      return;
    }
    if (file == null) return;
    final picked = file;

    BackupContents? contents;
    while (contents == null) {
      if (!mounted) return;
      final password = await showDialog<String>(
        context: context,
        builder: (_) => _PasswordDialog(fileName: shownFileName(picked.name)),
      );
      if (password == null || !mounted) return;
      _setBusy(tr('백업 파일을 여는 중이에요'), note: tr('비밀번호를 맞춰 보는 데 몇 초 걸릴 수 있어요'));
      try {
        contents = await ref.read(backupServiceProvider).open(picked.bytes, password);
      } on BackupException catch (e) {
        if (!mounted) return;
        _setBusy(null);
        showMessage(context, e.message);
        // 비밀번호가 틀렸을 때만 다시 묻는다. 다른 문제는 파일을 바꿔야 한다.
        if (e.problem != BackupProblem.wrongPassword) return;
      } catch (_) {
        if (mounted) showMessage(context, tr('파일을 열지 못했어요'));
        return;
      } finally {
        if (mounted) _setBusy(null);
      }
    }
    if (!mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _RestorePreview(contents: contents!),
    );
    if (ok != true || !mounted) return;
    final keepLang = currentLang;
    _setBusy(tr('기록을 바꾸는 중이에요'));
    try {
      final kept = await ref.read(backupServiceProvider).restore(contents);
      // 화면 언어는 이 기기에서 고른 그대로 둔다.
      await ref.read(settingsRepoProvider).setLanguage(keepLang.name);
      // '이런 일이 생기면' 조건도 복원한 기록에서 다시 읽는다.
      ref.invalidate(scenarioDraftProvider);
      ref.read(dataVersionProvider.notifier).bump();
      if (!mounted) return;
      showMessage(context, kept == null ? tr('복원했어요') : tr('복원했어요. 바꾸기 전 기록은 기기 안에 한 부 남겨 뒀어요.'));
      Navigator.of(context).popUntil((r) => r.isFirst);
    } on BackupException catch (e) {
      if (mounted) showMessage(context, '${e.message} ${tr('지금 기록은 그대로예요.')}');
    } catch (_) {
      if (mounted) showMessage(context, tr('복원하지 못했어요. 지금 기록은 그대로예요.'));
    } finally {
      if (mounted) _setBusy(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final busy = _busy;
    final busyNote = _busyNote;
    return Scaffold(
      appBar: AppBar(title: Text(tr('백업·복원'))),
      body: LayoutBuilder(
        builder: (context, frame) => ListView(
          padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
          children: [
            if (showWebStorageNotes) ...[
              const SizedBox(height: Space.m),
              StatusNote(
                key: const ValueKey('backup-web-storage'),
                icon: Icons.public_outlined,
                title: tr('웹판 기록은 이 브라우저 안에만 있어요'),
                body: tr(
                  '사이트 데이터를 지우면 기록도 함께 지워지고, 다른 기기나 브라우저와 자동으로 맞춰지지 않아요. 아이폰 사파리는 오래 열지 않은 사이트의 기록을 지울 수 있으니 홈 화면에 추가해 쓰고, 가끔 백업 파일을 만들어 두세요.',
                ),
              ),
            ],
            SectionTitle(tr('백업 만들기')),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr('지갑, 거래, 예정, 근무, 세금, 여행 기록을 한 파일로 묶어 비밀번호로 잠가요. 파일은 내가 고른 곳에만 저장되고 앱이 따로 올리지 않아요.'),
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: Space.m),
                  // 카드 안이라 바탕 없이(상자 안에 상자를 만들지 않게).
                  StatusNote(
                    plain: true,
                    tone: Tone.warn,
                    icon: Icons.key_off_outlined,
                    title: tr('비밀번호를 잊으면 아무도 열 수 없어요'),
                    body: tr('앱에도 비밀번호를 되찾는 방법이 없어요. 잊어버리지 않을 곳에 따로 적어 두세요.'),
                  ),
                  const SizedBox(height: Space.m),
                  Builder(
                    builder: (button) => FilledButton.icon(
                      key: const ValueKey('backup-create'),
                      onPressed: busy == null ? () => _create(globalRectOf(button)) : null,
                      icon: const Icon(Icons.lock_outline),
                      label: Text(tr('백업 파일 만들기')),
                    ),
                  ),
                ],
              ),
            ),
            SectionTitle(tr('백업에서 복원')),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr('복원하면 지금 앱에 있는 기록이 백업 파일 내용으로 모두 바뀌어요. 파일을 고르고 비밀번호를 넣으면, 바꾸기 전에 무엇이 들어 있는지 먼저 보여 드려요.'),
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: Space.m),
                  AppButton(
                    key: const ValueKey('backup-restore'),
                    label: tr('백업 파일 고르기'),
                    icon: Icons.restore,
                    kind: AppButtonKind.neutral,
                    expand: true,
                    onPressed: busy == null ? _restore : null,
                  ),
                ],
              ),
            ),
            if (busy != null) ...[
              const SizedBox(height: Space.l),
              // 화면 읽기 프로그램도 진행 상황을 바로 읽도록 liveRegion.
              Semantics(
                container: true,
                liveRegion: true,
                child: Row(
                  key: const ValueKey('backup-busy'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                    const SizedBox(width: Space.m),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(busy, style: textTheme.bodyMedium),
                          if (busyNote != null) ...[
                            const SizedBox(height: 2),
                            Text(busyNote, style: textTheme.bodySmall?.copyWith(color: context.colors.subInk)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 새 비밀번호 두 번 입력.
class _NewPasswordDialog extends StatefulWidget {
  const _NewPasswordDialog();

  @override
  State<_NewPasswordDialog> createState() => _NewPasswordDialogState();
}

class _NewPasswordDialogState extends State<_NewPasswordDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _ok() {
    if (_first.text.length < BackupService.minPasswordLength) {
      return setState(() => _error = tr('비밀번호는 8자 이상으로 정해 주세요'));
    }
    if (_first.text != _second.text) return setState(() => _error = tr('두 비밀번호가 달라요'));
    Navigator.of(context).pop(_first.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('백업 비밀번호 정하기')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('8자 이상으로 정해 주세요. 잊으면 이 백업은 열 수 없어요.')),
            const SizedBox(height: Space.m),
            TextField(
              key: const ValueKey('backup-password'),
              controller: _first,
              obscureText: true,
              autofocus: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(labelText: tr('비밀번호')),
            ),
            const SizedBox(height: Space.m),
            TextField(
              key: const ValueKey('backup-password-again'),
              controller: _second,
              obscureText: true,
              onSubmitted: (_) => _ok(),
              decoration: InputDecoration(labelText: tr('한 번 더'), errorText: _error, errorMaxLines: 2),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('닫기'))),
        FilledButton(key: const ValueKey('backup-password-ok'), onPressed: _ok, child: Text(tr('만들기'))),
      ],
    );
  }
}

/// 복원할 백업의 비밀번호.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.fileName});

  final String fileName;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('백업 비밀번호')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.fileName, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: Space.m),
          TextField(
            key: const ValueKey('restore-password'),
            controller: _password,
            obscureText: true,
            autofocus: true,
            onSubmitted: (v) => Navigator.of(context).pop(v),
            decoration: InputDecoration(labelText: tr('비밀번호')),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('닫기'))),
        FilledButton(
          key: const ValueKey('restore-password-ok'),
          onPressed: () => Navigator.of(context).pop(_password.text),
          child: Text(tr('열기')),
        ),
      ],
    );
  }
}

/// 바꾸기 전에 백업에 무엇이 들었는지 보여 준다.
class _RestorePreview extends StatelessWidget {
  const _RestorePreview({required this.contents});

  final BackupContents contents;

  @override
  Widget build(BuildContext context) {
    final rows = [
      (tr('만든 때'), fmtTokyoDateTime(contents.createdAt.millisecondsSinceEpoch)),
      (tr('지갑·카드'), tr('{n}개', {'n': contents.wallets})),
      (tr('거래'), tr('{n}건', {'n': contents.count('entry')})),
      (tr('예정'), tr('{n}건', {'n': contents.count('plan')})),
      (tr('근무'), tr('{n}건', {'n': contents.count('shift')})),
      (tr('여행'), tr('{n}개', {'n': contents.count('trip')})),
    ];
    return AlertDialog(
      key: const ValueKey('restore-preview'),
      title: Text(tr('이 백업으로 바꿀까요?')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(child: Text(label)),
                    Text(value, style: const TextStyle(fontWeight: FontWeight.w700).merge(numberStyle)),
                  ],
                ),
              ),
            const SizedBox(height: Space.m),
            Text(
              kIsWeb
                  ? tr('지금 앱에 있는 기록은 모두 이 내용으로 바뀌어요. 웹에서는 바꾸기 전 기록을 따로 남기지 못하니, 필요하면 먼저 지금 기록을 백업해 두세요.')
                  : tr('지금 앱에 있는 기록은 모두 이 내용으로 바뀌어요. 바꾸기 직전 기록은 기기 안에 한 부 따로 남겨 둬요.'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('닫기'))),
        FilledButton(
          key: const ValueKey('restore-confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(tr('이 백업으로 바꾸기')),
        ),
      ],
    );
  }
}
