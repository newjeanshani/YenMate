import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// GitHub Pages 사이트 맨 위(pages_root/)와 배포 설정이 '공유 링크로만 열기'를 지키는지 확인한다(빌드 없이 읽기만).
///
/// 앱은 https://<사용자>.github.io/<저장소>/<공유 경로>/ 에만 있고, 공유 경로는 Actions 비밀값에만 있다.
/// 누구나 받아 볼 수 있는 맨 위 파일에서 그 경로를 알아낼 수 없어야 한다.
void main() {
  final notice = File('pages_root/index.html').readAsStringSync();
  final notFound = File('pages_root/404.html').readAsStringSync();
  final retire = File('pages_root/sw.js').readAsStringSync();
  final appIndex = File('web/index.html').readAsStringSync();
  final appWorker = File('web/sw.js').readAsStringSync();
  final pwa = File('web/pwa.js').readAsStringSync();
  final assemble = File('tool/assemble_pages.py').readAsStringSync();
  final workflow = File('.github/workflows/web.yml').readAsStringSync();

  test('맨 위 화면: 검색에서 빠지고, 스크립트가 없고, 앱 쪽 주소로 보내지 않는다', () {
    for (final page in [notice, notFound]) {
      expect(page, contains('<meta name="robots" content="noindex, nofollow">'));
      expect(page, contains('<meta name="referrer" content="no-referrer">'));
      expect(page, contains("default-src 'none'"));
      expect(page, isNot(contains('<script')));
      expect(page, isNot(contains('http-equiv="refresh"')));
      final links = RegExp(r'href="([^"]*)"').allMatches(page).map((m) => m.group(1)!);
      // 바깥 링크(GitHub 저장소)와 data: 아이콘만 둔다. 상대 주소가 있으면 앱 위치를 짐작하는 실마리가 된다.
      expect(links, everyElement(anyOf(startsWith('https://github.com/'), startsWith('data:'))));
    }
  });

  test('옛 서비스 워커 정리: 자기 경로의 저장분만 지우고 등록을 푼다', () {
    // 앱의 서비스 워커와 같은 이름 규칙(yenmate:<경로>:<버전>)을 써야 옛 앱 저장분을 찾는다.
    expect(appWorker, contains(r'const PREFIX = `yenmate:${SCOPE.pathname}:`;'));
    expect(retire, contains('const scope = new URL(self.registration.scope);'));
    expect(retire, contains(r'const prefix = `yenmate:${scope.pathname}:`;'));
    expect(retire, contains('name.startsWith(prefix)'));
    expect(retire, contains('self.registration.unregister()'));
    expect(retire, isNot(contains("addEventListener('fetch'")));
    // 다시 부르는 화면은 옛 앱의 첫 화면뿐이다. 공유 링크로 연 새 앱 화면은 그대로 둔다.
    expect(retire, contains('.filter((client) => isOldAppPage(new URL(client.url), scope))'));
    expect(retire, contains(r'url.pathname === scope.pathname || url.pathname === `${scope.pathname}index.html`'));

    // 맨 위(/YenMate/)를 정리해도 공유 경로 앱(/YenMate/<공유 경로>/)의 저장분은 이름이 달라 남는다.
    String prefix(String scopePath) => 'yenmate:$scopePath:';
    expect('yenmate:/YenMate/:0123abcd'.startsWith(prefix('/YenMate/')), isTrue);
    expect('yenmate:/YenMate/k3v9q2x7m4p8t6w1/:0123abcd'.startsWith(prefix('/YenMate/')), isFalse);
  });

  test('새 버전 알림: 이 앱의 서비스 워커끼리만 견준다', () {
    // 옛 주소(사이트 맨 위)의 서비스 워커가 공유 링크 화면을 잠깐 맡아도 '새 버전'으로 착각하지 않는다.
    expect(pwa, contains("var ownWorkerUrl = new URL('sw.js', document.baseURI).href;"));
    // 화면을 맡은 서비스 워커가 이 앱의 한 버전에서 다른 버전으로 바뀔 때만 버전이 바뀐 것으로 본다.
    expect(pwa, contains('var controller = navigator.serviceWorker.controller;'));
    expect(pwa, contains('if (!isOwn(previous) || !isOwn(controller) || previous === controller) return;'));
    // 처음 설치는 알리지 않는다: 이 앱의 다른 버전이 화면을 맡고 있을 때만 '새 버전'이다.
    // 사파리는 '설치 끝'을 늦게 알려, 그때 이미 그 서비스 워커가 화면을 맡고 있기도 하다(2026-12-15 확인).
    expect(
      pwa,
      contains('if (isOwn(current) && current !== worker && active && active !== worker) announceUpdate(worker);'),
    );
    expect(pwa, contains("if (worker.state === 'installed') announceIfWaiting(worker);"));
    expect(pwa, contains('if (registration.waiting) announceIfWaiting(registration.waiting);'));
    expect(pwa, contains('if (!worker || worker === trackedWorker) return;'));
    expect(pwa, isNot(contains('!!navigator.serviceWorker.controller')));
    // '지금 적용'은 기다리는 버전이 없으면 다시 열기만 한다(아무 일도 안 일어나는 버튼이 되지 않게).
    expect(pwa, contains("if (waitingWorker && waitingWorker.state === 'installed')"));
  });

  test('앱 페이지: 검색에서 빠지고, 바깥으로 주소를 싣지 않는다', () {
    expect(appIndex, contains('<meta name="robots" content="noindex, nofollow">'));
    expect(appIndex, contains('<meta name="referrer" content="no-referrer">'));
  });

  test('배포: 공유 경로는 비밀값으로만 받고, 사이트 묶음을 올린 뒤 지운다', () {
    expect(workflow, contains(r'${{ secrets.PAGES_APP_DIR }}'));
    expect(workflow, contains('YENMATE_HIDE_BASE=1 tool/build_web.sh'));
    expect(workflow, contains('tool/assemble_pages.py build/web build/pages'));
    expect(workflow, contains('path: build/pages'));
    expect(workflow, contains('actions/artifacts/'));
    for (final name in ['index.html', '404.html', 'sw.js']) {
      expect(assemble, contains('"$name"'), reason: 'assemble_pages.py가 $name을 맨 위에 복사해야 한다');
    }
  });
}
