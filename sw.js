const CACHE_NAME = 'syncy-v3';
const urlsToCache = [
  '/',
  '/index.html',
  'https://cdn.tailwindcss.com',
  '/icon.svg'
];

self.addEventListener('install', event => {
  self.skipWaiting();
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(cache => {
        console.log('Opened cache');
        return cache.addAll(urlsToCache);
      })
  );
});

self.addEventListener('fetch', event => {
  event.respondWith(
    caches.match(event.request)
      .then(response => {
        return response || fetch(event.request);
      }
    )
  );
});

self.addEventListener('activate', event => {
  const cacheWhitelist = [CACHE_NAME];
  event.waitUntil(
    caches.keys().then(cacheNames => {
      return Promise.all(
        cacheNames.map(cacheName => {
          if (cacheWhitelist.indexOf(cacheName) === -1) {
            return caches.delete(cacheName);
          }
        })
      );
    })
  );
});

// Listen for periodic background sync events
self.addEventListener('periodicsync', (event) => {
  if (event.tag === 'update-wallpaper') {
    event.waitUntil(fetchAndUpdateWallpaper());
  }
});

async function fetchAndUpdateWallpaper() {
    const detailedPrompt = 'A new beautiful background wallpaper';
    const imageUrl = `https://picsum.photos/1920/1080?random=${Date.now()}`;

    // Notify user
    await self.registration.showNotification('New Wallpaper Ready!', {
      body: 'A new wallpaper has been fetched for you.',
      icon: '/icon.svg',
      tag: 'new-wallpaper-notification'
    });
    
    // Send message to any open clients
    const clients = await self.clients.matchAll({
      includeUncontrolled: true,
      type: 'window',
    });

    clients.forEach(client => {
      client.postMessage({
        type: 'NEW_WALLPAPER_FETCHED',
        payload: {
          imageUrl,
          detailedPrompt
        }
      });
    });
}
