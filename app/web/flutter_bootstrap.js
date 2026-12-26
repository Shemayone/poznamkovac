{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    // Znak, který v přibalených písmech není, se nesmí stahovat od Googlu.
    fontFallbackBaseUrl: 'assets/fonts/fallback/',
  },
});

// Bez připojení se appka otevře z kopie v prohlížeči, viz offline.js.
if ('serviceWorker' in navigator) {
  window.addEventListener('load', async () => {
    try {
      await navigator.serviceWorker.register('offline.js');
      const { active } = await navigator.serviceWorker.ready;
      // Co se načetlo dřív, než kopírování začalo.
      active.postMessage([location.href, ...performance.getEntriesByType('resource').map((z) => z.name)]);
    } catch (chyba) {
      console.warn('Appka se bez připojení neotevře:', chyba);
    }
  });
}
