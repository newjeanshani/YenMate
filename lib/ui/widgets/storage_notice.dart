import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:material_ui/material_ui.dart';

import '../../data/storage_mode.dart';
import '../../i18n/i18n.dart';
import 'common.dart';

/// 웹판이면 시작 화면·백업 화면에 브라우저 저장소의 한계(사이트 데이터를 지우면 기록도 지워지고,
/// 기기끼리 맞춰지지 않음)를 적는다. 화면 테스트에서는 [debugShowWebStorageNotes]로 켠다.
bool get showWebStorageNotes => kIsWeb || debugShowWebStorageNotes;

@visibleForTesting
bool debugShowWebStorageNotes = false;

/// 웹에서 기록이 제대로 저장되지 않는 브라우저면 모든 화면 맨 위에 알린다.
/// 휴대폰 앱은 늘 [StorageMode.persistent]라 아무것도 더 그리지 않는다.
class StorageNotice extends StatelessWidget {
  const StorageNotice({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<StorageMode>(
    valueListenable: storageMode,
    builder: (context, mode, _) {
      final note = switch (mode) {
        StorageMode.persistent => null,
        StorageMode.memoryOnly => StatusNote(
          key: const ValueKey('storage-memory-only'),
          tone: Tone.warn,
          icon: Icons.warning_amber_rounded,
          title: tr('이 브라우저에서는 기록이 저장되지 않아요'),
          body: tr('새로 고치거나 창을 닫으면 입력한 내용이 사라져요. 시크릿 창이 아닌 일반 창에서, 최신 브라우저로 열어 주세요.'),
        ),
        StorageMode.singleTab => StatusNote(
          key: const ValueKey('storage-single-tab'),
          icon: Icons.tab_outlined,
          title: tr('이 브라우저에서는 탭 하나로만 열어 주세요'),
          body: tr('두 탭에서 같이 고치면 한쪽 기록이 덮어써질 수 있어요.'),
        ),
      };
      return Column(
        children: [
          if (note != null)
            Material(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: SafeArea(
                bottom: false,
                child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: note),
              ),
            ),
          // 앱 본문은 늘 같은 자리에 둔다(안내가 나타나도 열린 화면이 다시 만들어지지 않게).
          Expanded(
            key: const ValueKey('app-body'),
            child: MediaQuery.removePadding(context: context, removeTop: note != null, child: child),
          ),
        ],
      );
    },
  );
}
