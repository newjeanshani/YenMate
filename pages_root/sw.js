// 사이트 맨 위(https://<사용자>.github.io/<저장소>/)에 남은 옛 서비스 워커를 정리한다.
//
// 2026년 12월 14일 한때 앱을 이 주소에 바로 올렸다. 지금 앱은 공유 링크 경로(…/<저장소>/<공유 경로>/)에만 있고,
// 이 주소에는 안내 화면(index.html)만 있다. 그때 이 주소를 열어 본 브라우저에는 옛 서비스 워커가 남아 있어서
// 저장해 둔 옛 앱이 계속 뜬다. 그 브라우저가 이 주소를 열면 옛 서비스 워커가 저장해 둔 옛 앱을 한 번 더
// 보여 주고, 그동안 새 버전을 확인하러 이 파일을 받아 아래 순서로 정리한다.
//   1. 옛 앱이 저장한 파일 묶음(`yenmate:<이 경로>:<버전>`)만 지운다. 공유 링크 경로의 앱이 쓰는 묶음
//      (`yenmate:<이 경로><공유 경로>/:<버전>`)과 기록(SQLite)은 건드리지 않는다.
//   2. 이 등록을 지운다.
//   3. 옛 앱이 열려 있던 화면(이 주소의 첫 화면)을 다시 불러 안내 화면이 보이게 한다. 공유 링크로 연 새 앱
//      화면은 이미 새 파일로 열렸으므로 다시 부르지 않는다(쓰던 내용이 날아가지 않게).
//      iOS 사파리(시뮬레이터, 2026-12-15)에서는 열려 있던 옛 화면이 곧바로 바뀌지 않았다. 그래도 1·2는
//      끝나므로, 다음에 이 주소를 열면 안내 화면이 보인다.
//
// 안내 화면은 서비스 워커를 등록하지 않으므로, 처음 오는 사람에게는 이 파일이 쓰이지 않는다.
// 옛 브라우저가 언제 다시 확인하러 올지 모르므로 이 파일은 계속 둔다.
'use strict';

self.addEventListener('install', () => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(retire());
});

async function retire() {
  const scope = new URL(self.registration.scope);
  const prefix = `yenmate:${scope.pathname}:`;
  const names = await caches.keys();
  await Promise.all(names.filter((name) => name.startsWith(prefix)).map((name) => caches.delete(name)));
  await self.registration.unregister();
  const windows = await self.clients.matchAll({ type: 'window' });
  await Promise.all(
    windows
      .filter((client) => isOldAppPage(new URL(client.url), scope))
      .map((client) => (typeof client.navigate === 'function' ? client.navigate(client.url).catch(() => null) : null)),
  );
}

/** 옛 앱의 첫 화면(…/<저장소>/ 또는 …/<저장소>/index.html, 뒤의 #·? 무관)인지. */
function isOldAppPage(url, scope) {
  return url.pathname === scope.pathname || url.pathname === `${scope.pathname}index.html`;
}
