// Nechává v prohlížeči kopii appky, aby se otevřela i bez připojení.
// Data ze serveru (/api) sem nepatří, o ta se stará appka.
'use strict';

const KOPIE = 'poznamkovac-appka';

const patriSem = (adresa) =>
  adresa.href.startsWith(self.registration.scope) &&
  !adresa.href.slice(self.registration.scope.length).startsWith('api/');

const uloz = async (dotaz, odpoved) => {
  if (odpoved.ok && odpoved.type === 'basic') await (await caches.open(KOPIE)).put(dotaz, odpoved);
};

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (u) => u.waitUntil(self.clients.claim()));

self.addEventListener('message', (u) => {
  // Úvodní stránka zastoupí bez připojení i adresy bloků, které se ještě neotevřely.
  const adresy = [self.registration.scope, ...(Array.isArray(u.data) ? u.data : [])].filter((a) => patriSem(new URL(a)));
  u.waitUntil(Promise.allSettled(adresy.map(async (a) => uloz(a, await fetch(a)))));
});

self.addEventListener('fetch', (u) => {
  if (u.request.method !== 'GET' || !patriSem(new URL(u.request.url))) return;
  u.respondWith(
    (async () => {
      try {
        // Nejdřív síť, aby se nová verze projevila hned.
        const odpoved = await fetch(u.request);
        u.waitUntil(uloz(u.request, odpoved.clone()));
        return odpoved;
      } catch (chyba) {
        const kopie = await caches.open(KOPIE);
        const nalezena =
          (await kopie.match(u.request)) ??
          (u.request.mode === 'navigate' ? await kopie.match(self.registration.scope) : undefined);
        if (nalezena) return nalezena;
        throw chyba;
      }
    })(),
  );
});
