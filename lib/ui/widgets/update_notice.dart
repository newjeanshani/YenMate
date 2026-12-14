import 'package:material_ui/material_ui.dart';

import '../../data/app_update.dart';
import '../../i18n/i18n.dart';
import 'common.dart';

/// 웹판(PWA)이 새 버전을 받아 두면 모든 화면 맨 위에 알리고, 누르면 바로 적용한다.
/// '나중에'를 누르면 이번에는 숨긴다(앱을 모두 닫았다가 다시 열 때 새 버전이 켜진다).
/// 휴대폰 앱은 [appUpdateReady]가 늘 false라 아무것도 더 그리지 않는다.
class UpdateNotice extends StatefulWidget {
  const UpdateNotice({super.key, required this.child});

  final Widget child;

  @override
  State<UpdateNotice> createState() => _UpdateNoticeState();
}

class _UpdateNoticeState extends State<UpdateNotice> {
  bool _later = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: appUpdateReady,
    builder: (context, ready, _) {
      final show = ready && !_later;
      return Column(
        children: [
          if (show)
            Material(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: StatusNote(
                    key: const ValueKey('update-ready'),
                    icon: Icons.system_update_alt_rounded,
                    title: tr('새 버전이 준비됐어요'),
                    body: tr('지금 적용하면 앱을 다시 열어요. 쓰던 내용이 있으면 먼저 저장해 주세요.'),
                    action: Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          key: const ValueKey('update-apply'),
                          onPressed: () => applyAppUpdate(),
                          child: Text(tr('지금 적용')),
                        ),
                        TextButton(
                          key: const ValueKey('update-later'),
                          onPressed: () => setState(() => _later = true),
                          child: Text(tr('나중에')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // 앱 본문은 늘 같은 자리에 둔다(안내가 나타나도 열린 화면이 다시 만들어지지 않게).
          Expanded(
            key: const ValueKey('app-body'),
            child: MediaQuery.removePadding(context: context, removeTop: show, child: widget.child),
          ),
        ],
      );
    },
  );
}
