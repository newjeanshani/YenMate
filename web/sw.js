// YenMate 서비스 워커.
//
// 앱 파일(화면·엔진·글꼴·SQLite)을 기기에 저장해 두고, 그다음부터는 인터넷 없이도 그 파일로 앱을 연다.
// 기록(지갑·거래 등)은 여기가 아니라 브라우저 저장소의 SQLite에 있다(lib/data/connection_web.dart).
//
// - 파일 목록과 SHA-256은 빌드할 때 tool/web_postbuild.py가 아래 BUILD 자리에 넣는다. 파일이 하나라도
//   바뀌면 이 파일 내용도 바뀌므로, 브라우저가 새 버전을 알아채고 새 목록대로 받아 둔다.
// - 받은 파일은 SHA-256을 확인한 뒤에만 저장한다. 새 버전과 옛 버전 파일이 섞이지 않게 하기 위해서다.
// - 새 버전은 바로 켜지 않고 기다린다. 화면의 '지금 적용'(pwa.js의 SKIP_WAITING)이나, 앱을 모두 닫았다가
//   다시 열 때 켜진다.
// - 다른 사이트로 가는 요청(환율 API 등)은 건드리지 않는다.
//
// BUILD를 채우지 않은 개발용 빌드(flutter run)에서는 아무것도 저장하지 않고, 예전에 저장한 것도 지운다.
'use strict';

const BUILD = /*__YENMATE_BUILD__*/ null;

const SCOPE = new URL(self.registration.scope);
// 같은 주소(예: github.io)에 다른 앱이나 다른 경로의 YenMate가 있어도 서로의 저장분을 지우지 않게 경로를 넣는다.
const PREFIX = `yenmate:${SCOPE.pathname}:`;
const CACHE = BUILD ? PREFIX + BUILD.version : null;
const FILES = new Map(BUILD ? BUILD.files.map((file) => [file.path, file]) : []);
const HASH_HEADER = 'x-yenmate-sha256';

/** 앱 폴더 안 경로(`main.dart.js`, 맨 위는 `index.html`). 앱 폴더 밖이면 null. */
function appPath(url) {
  if (url.origin !== SCOPE.origin || !url.pathname.startsWith(SCOPE.pathname)) return null;
  const path = decodeURIComponent(url.pathname.slice(SCOPE.pathname.length));
  return path === '' ? 'index.html' : path;
}

function cacheKey(path) {
  return new URL(path, SCOPE).href;
}

async function sha256Hex(buffer) {
  const digest = await crypto.subtle.digest('SHA-256', buffer);
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('');
}

/**
 * [file]을 받아 SHA-256이 목록과 같은지 확인한다. 먼저 브라우저 HTTP 캐시를 쓰고(첫 방문 때 페이지가
 * 이미 받은 파일을 다시 내려받지 않게), 내용이 다르면 서버에서 새로 받는다. 그래도 다르면 실패한다.
 */
async function fetchVerified(file) {
  for (const cacheMode of ['default', 'reload']) {
    const response = await fetch(cacheKey(file.path), { cache: cacheMode, credentials: 'same-origin' });
    if (!response.ok) throw new Error(`${file.path}: HTTP ${response.status}`);
    const body = await response.arrayBuffer();
    if ((await sha256Hex(body)) !== file.sha256) continue;
    const headers = new Headers({ [HASH_HEADER]: file.sha256 });
    const type = response.headers.get('content-type');
    if (type) headers.set('content-type', type);
    return new Response(body, { status: 200, statusText: 'OK', headers });
  }
  throw new Error(`${file.path}: content does not match this build`);
}

/** [items]마다 [task]를 많아야 [limit]개씩 동시에 돌린다. */
async function forEachLimited(items, limit, task) {
  const queue = [...items];
  const workers = Array.from({ length: Math.min(limit, queue.length) }, async () => {
    while (queue.length > 0) await task(queue.shift());
  });
  await Promise.all(workers);
}

async function previousCaches() {
  const names = (await caches.keys()).filter((name) => name.startsWith(PREFIX) && name !== CACHE);
  return Promise.all(names.map((name) => caches.open(name)));
}

async function install() {
  if (!BUILD) {
    await self.skipWaiting();
    return;
  }
  const cache = await caches.open(CACHE);
  const previous = await previousCaches();

  // 늘 필요한 파일(core)에 더해, 지난 버전에서 이 브라우저가 실제로 쓰던 파일(고른 그래픽 엔진,
  // 쓴 적 있는 대체 글꼴 등)도 받아 둔다. 새 버전에서도 인터넷 없이 열리게 하기 위해서다.
  const usedBefore = new Set();
  for (const old of previous) {
    for (const request of await old.keys()) {
      const path = appPath(new URL(request.url));
      if (path) usedBefore.add(path);
    }
  }
  const wanted = BUILD.files.filter((file) => file.core || usedBefore.has(file.path));

  await forEachLimited(wanted, 4, async (file) => {
    const key = cacheKey(file.path);
    const current = await cache.match(key);
    if (current && current.headers.get(HASH_HEADER) === file.sha256) return;
    // 내용이 그대로인 파일은 지난 버전에서 옮겨 온다(다시 내려받지 않는다).
    for (const old of previous) {
      const kept = await old.match(key);
      if (kept && kept.headers.get(HASH_HEADER) === file.sha256) {
        await cache.put(key, kept);
        return;
      }
    }
    await cache.put(key, await fetchVerified(file));
  });
}

async function activate() {
  // 지난 버전 파일을 지운다. 개발용 빌드(BUILD 없음)면 이 앱이 저장한 것을 모두 지운다.
  const names = await caches.keys();
  await Promise.all(names.filter((name) => name.startsWith(PREFIX) && name !== CACHE).map((name) => caches.delete(name)));
  await self.clients.claim();
}

/** 페이지가 받은 파일 가운데 목록에 있는 것을 저장한다(pwa.js의 CACHE_URLS). */
async function cacheUsed(urls) {
  const cache = await caches.open(CACHE);
  const files = new Map();
  for (const url of urls) {
    let path = null;
    try {
      path = appPath(new URL(url));
    } catch (_) {
      continue;
    }
    const file = path && FILES.get(path);
    if (file) files.set(file.path, file);
  }
  await forEachLimited([...files.values()], 2, async (file) => {
    const key = cacheKey(file.path);
    if (await cache.match(key)) return;
    try {
      await cache.put(key, await fetchVerified(file));
    } catch (_) {
      // 받지 못했거나 이미 새 버전이 올라가 내용이 다르면 저장하지 않는다. 다음에 쓸 때 다시 시도한다.
    }
  });
}

async function respond(file, request) {
  const cache = await caches.open(CACHE);
  const key = cacheKey(file.path);
  const hit = await cache.match(key);
  if (hit) return hit;
  try {
    const response = await fetchVerified(file);
    await cache.put(key, response.clone());
    return response;
  } catch (_) {
    // 내용이 목록과 다르면(그사이 새 버전이 올라간 경우 등) 저장하지 않고 서버가 준 그대로 넘긴다.
    return fetch(request);
  }
}

self.addEventListener('install', (event) => {
  event.waitUntil(install());
});

self.addEventListener('activate', (event) => {
  event.waitUntil(activate());
});

self.addEventListener('message', (event) => {
  const data = event.data || {};
  if (data.type === 'SKIP_WAITING') {
    self.skipWaiting();
  } else if (data.type === 'CACHE_URLS' && BUILD && Array.isArray(data.urls)) {
    event.waitUntil(cacheUsed(data.urls));
  }
});

self.addEventListener('fetch', (event) => {
  if (!BUILD) return;
  const request = event.request;
  if (request.method !== 'GET') return;
  let path = null;
  try {
    path = appPath(new URL(request.url));
  } catch (_) {
    return;
  }
  if (!path) return;
  // 화면 이동은 앱 첫 화면만 맡는다. 없는 주소는 서버(GitHub Pages의 404.html)에 맡긴다.
  if (request.mode === 'navigate' && path !== 'index.html') return;
  const file = FILES.get(path);
  if (!file) return;
  event.respondWith(respond(file, request));
});
