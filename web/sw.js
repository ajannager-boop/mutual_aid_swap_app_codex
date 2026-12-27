// Elver service worker: makes the PWA installable on desktop
// Chrome / Android (fetch handler + manifest) and keeps a small
// offline shell. Flutter's generated service worker is a
// self-unregistering stub, so the app registers this one instead
// (see flutter_bootstrap.js: loader runs without SW settings).
'use strict';

var CACHE = 'elver-shell-v1';
var SHELL = [
  '/',
  '/get',
  '/manifest.json',
  '/icons/Icon-192.png',
  '/icons/Icon-512.png',
  '/icons/Icon-maskable-512.png'
];

self.addEventListener('install', function (event) {
  event.waitUntil(
    caches.open(CACHE).then(function (cache) {
      // Best-effort precache; a missing asset must not block install.
      return Promise.all(SHELL.map(function (url) {
        return cache.add(url).catch(function () {});
      }));
    }).then(function () { return self.skipWaiting(); })
  );
});

self.addEventListener('activate', function (event) {
  event.waitUntil(
    caches.keys().then(function (keys) {
      return Promise.all(keys.map(function (key) {
        return key === CACHE ? null : caches.delete(key);
      }));
    }).then(function () { return self.clients.claim(); })
  );
});

self.addEventListener('fetch', function (event) {
  var request = event.request;
  if (request.method !== 'GET') return;
  var url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  // Network-first so updates land immediately; cache is only an
  // offline fallback for the shell and static assets.
  event.respondWith(
    fetch(request).then(function (response) {
      if (response && response.ok &&
          (request.mode === 'navigate' ||
           /\.(png|json|html)$/.test(url.pathname))) {
        var copy = response.clone();
        caches.open(CACHE).then(function (cache) {
          cache.put(request, copy);
        });
      }
      return response;
    }).catch(function () {
      return caches.match(request).then(function (cached) {
        if (cached) return cached;
        if (request.mode === 'navigate') return caches.match('/');
        return Response.error();
      });
    })
  );
});
