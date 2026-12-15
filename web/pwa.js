// YenMate 웹판(PWA) 연결.
//
// - 서비스 워커(sw.js)를 등록해 앱 파일을 기기에 저장한다. 그다음부터는 인터넷 없이도 열린다.
// - 새 버전을 받아 두면 Flutter 화면에 알린다(window.yenmatePwa → lib/data/app_update_bridge_web.dart).
// - 첫 화면이 그려지면 로딩 표시를 지우고, 이 브라우저가 실제로 받은 파일(그래픽 엔진 종류 등)도
//   오프라인용으로 저장하게 하고, 브라우저에 기록을 오래 보관해 달라고 요청한다.
//
// 서비스 워커는 https 주소와 localhost에서만 동작한다. 지원하지 않는 브라우저에서도 앱은 그대로 열린다.
(function () {
  'use strict';

  var updateListeners = [];
  var updateReady = false;
  var waitingWorker = null;
  var updateRequested = false;

  function announceUpdate(worker) {
    waitingWorker = worker;
    updateReady = true;
    updateListeners.forEach(function (listener) {
      try {
        listener();
      } catch (error) {
        console.error('YenMate: update listener failed', error);
      }
    });
  }

  // Flutter 쪽에서 부른다.
  window.yenmatePwa = {
    // 새 버전이 준비되면 [listener]를 부른다. 이미 준비돼 있으면 바로 부른다.
    onUpdateReady: function (listener) {
      updateListeners.push(listener);
      if (updateReady) listener();
    },
    // 기다리는 새 버전을 켜고 앱을 다시 연다. 그사이 새 버전이 이미 켜졌으면 다시 열기만 한다.
    applyUpdate: function () {
      updateRequested = true;
      if (waitingWorker && waitingWorker.state === 'installed') {
        waitingWorker.postMessage({ type: 'SKIP_WAITING' });
      } else {
        window.location.reload();
      }
    },
  };

  window.addEventListener(
    'flutter-first-frame',
    function () {
      var loading = document.getElementById('yenmate-loading');
      if (loading) loading.remove();
      cacheLoadedFiles();
      requestPersistentStorage();
    },
    { once: true }
  );

  if (!('serviceWorker' in navigator)) return;

  // 이 앱의 서비스 워커 주소. 같은 사이트의 다른 경로에 남은 서비스 워커(예: 예전에 앱을 올렸던 사이트
  // 맨 위의 것)가 이 화면을 잠깐 맡을 수 있으므로, '새 버전'인지는 이 주소의 서비스 워커로만 판단한다.
  var ownWorkerUrl = new URL('sw.js', document.baseURI).href;
  function isOwn(worker) {
    return !!worker && worker.scriptURL === ownWorkerUrl;
  }

  // 지금 이 화면을 맡은 서비스 워커.
  var controller = navigator.serviceWorker.controller;
  navigator.serviceWorker.addEventListener('controllerchange', function () {
    var previous = controller;
    controller = navigator.serviceWorker.controller;
    // 이 앱의 한 버전이 맡던 화면을 이 앱의 다른 버전이 넘겨받았을 때만 버전이 바뀐 것이다.
    // 처음 설치했을 때, 다른 경로의 서비스 워커에서 넘어왔을 때, 같은 서비스 워커를 다시 알릴 때는
    // 화면이 이미 최신이므로 다시 열지도 알리지도 않는다.
    if (!isOwn(previous) || !isOwn(controller) || previous === controller) return;
    if (updateRequested) {
      updateRequested = false;
      window.location.reload();
      return;
    }
    // 다른 탭에서 새 버전을 켰다. 이 탭은 쓰던 내용을 지키도록 저절로 다시 열지 않고 알리기만 한다.
    announceUpdate(null);
  });

  window.addEventListener('load', function () {
    navigator.serviceWorker
      .register('sw.js', { scope: './', updateViaCache: 'none' })
      .then(watchForUpdates)
      .catch(function (error) {
        console.warn('YenMate: service worker registration failed', error);
      });
  });

  function watchForUpdates(registration) {
    // [worker]가 이 화면을 맡은 이 앱의 다른 버전 뒤를 이으려고 기다릴 때만 '새 버전'으로 알린다.
    // 처음 설치는 알리지 않는다. 브라우저가 상태를 늦게 알려 주어, 설치가 끝났다는 소식보다
    // 그 서비스 워커가 이미 이 화면을 맡았다는 소식이 먼저 와도 알리지 않는다.
    function announceIfWaiting(worker) {
      var current = navigator.serviceWorker.controller;
      var active = registration.active;
      if (isOwn(current) && current !== worker && active && active !== worker) announceUpdate(worker);
    }
    // 처음 설치할 때는 등록이 끝난 직후와 updatefound 때 같은 서비스 워커가 두 번 들어오므로 한 번만 지켜본다.
    var trackedWorker = null;
    function track(worker) {
      if (!worker || worker === trackedWorker) return;
      trackedWorker = worker;
      worker.addEventListener('statechange', function () {
        if (worker.state === 'installed') announceIfWaiting(worker);
      });
    }

    if (registration.waiting) announceIfWaiting(registration.waiting);
    track(registration.installing);
    registration.addEventListener('updatefound', function () {
      track(registration.installing);
    });

    // 홈 화면 앱처럼 오래 열어 두는 경우에도 새 버전을 알도록, 다시 볼 때와 한 시간마다 확인한다.
    var lastCheck = Date.now();
    function check() {
      if (Date.now() - lastCheck < 10 * 60 * 1000) return;
      lastCheck = Date.now();
      registration.update().catch(function () {});
    }
    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'visible') check();
    });
    setInterval(check, 60 * 60 * 1000);
  }

  // 페이지가 받은 파일 목록을 서비스 워커에 넘긴다. 목록에 있는 앱 파일만 골라 저장한다.
  function cacheLoadedFiles() {
    if (!('serviceWorker' in navigator) || !window.performance || !performance.getEntriesByType) return;
    var urls = performance.getEntriesByType('resource').map(function (entry) {
      return entry.name;
    });
    navigator.serviceWorker.ready
      .then(function (registration) {
        if (registration.active) registration.active.postMessage({ type: 'CACHE_URLS', urls: urls });
      })
      .catch(function () {});
  }

  // 브라우저가 저장 공간이 부족할 때 이 사이트의 기록을 먼저 지우지 않도록 요청한다.
  // 크롬·사파리는 묻지 않고 스스로 정한다. 파이어폭스는 묻는 창을 띄우므로 저절로 요청하지 않는다.
  function requestPersistentStorage() {
    var storage = navigator.storage;
    if (!storage || !storage.persist || !storage.persisted) return;
    if (/firefox/i.test(navigator.userAgent)) return;
    storage
      .persisted()
      .then(function (persisted) {
        return persisted || storage.persist();
      })
      .catch(function () {});
  }
})();
