import React, { useState, useEffect, useCallback, useRef } from 'react';
import { Theme } from './types';
import { generateWallpaperPrompt } from './services/geminiService';
import WallpaperDisplay from './components/WallpaperDisplay';
import ControlPanel from './components/ControlPanel';
import SettingsModal from './components/SettingsModal';
import SyncModal from './components/SyncModal';
import { SunIcon, MoonIcon, SettingsIcon, LinkIcon, InstallIcon } from './components/icons';

const App: React.FC = () => {
  const [theme, setTheme] = useState<Theme>(() => 
    window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'
  );
  const [settings, setSettings] = useState(() => {
    const savedSettings = localStorage.getItem('syncy-settings');
    return savedSettings ? JSON.parse(savedSettings) : {
      autoRefreshInterval: 60,
      aspectRatio: 'auto',
    };
  });
  const [isSettingsOpen, setIsSettingsOpen] = useState(false);
  const [isSyncModalOpen, setIsSyncModalOpen] = useState(false);
  const [prompt, setPrompt] = useState('synthwave sunset');
  const [imageUrl, setImageUrl] = useState('');
  const [prevImageUrl, setPrevImageUrl] = useState('');
  const [isLoading, setIsLoading] = useState(true);
  const [detailedPrompt, setDetailedPrompt] = useState('');
  const channelRef = useRef<BroadcastChannel | null>(null);
  const [deferredPrompt, setDeferredPrompt] = useState<any>(null);
  const [syncRoom, setSyncRoom] = useState<string>('default');

  useEffect(() => {
    const mediaQuery = window.matchMedia('(prefers-color-scheme: dark)');
    const handleChange = () => setTheme(mediaQuery.matches ? 'dark' : 'light');
    mediaQuery.addEventListener('change', handleChange);
    return () => mediaQuery.removeEventListener('change', handleChange);
  }, []);

  useEffect(() => {
    document.documentElement.classList.toggle('dark', theme === 'dark');
  }, [theme]);

  useEffect(() => {
    localStorage.setItem('syncy-settings', JSON.stringify(settings));
  }, [settings]);
  
  useEffect(() => {
    const savedRoom = localStorage.getItem('syncy-room') || 'default';
    setSyncRoom(savedRoom);
  }, []);

  // Listens for messages from the Service Worker (for background sync)
  useEffect(() => {
    const handleServiceWorkerMessage = (event: MessageEvent) => {
      if (event.data && event.data.type === 'NEW_WALLPAPER_FETCHED') {
        const { imageUrl: newImageUrl, detailedPrompt: newDetailedPrompt } = event.data.payload;
        updateWallpaper(newImageUrl, "Background Refresh", newDetailedPrompt);
      }
    };
    navigator.serviceWorker.addEventListener('message', handleServiceWorkerMessage);
    return () => {
      navigator.serviceWorker.removeEventListener('message', handleServiceWorkerMessage);
    };
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [imageUrl]);

  const handleRoomChange = (newRoom: string) => {
    const room = newRoom.trim() ? newRoom.trim() : 'default';
    localStorage.setItem('syncy-room', room);
    setSyncRoom(room);
    if (channelRef.current) {
        channelRef.current.close();
    }
    channelRef.current = new BroadcastChannel(`syncy-room-${room}`);
    channelRef.current.onmessage = handleMessage;
  };
  
  const handleMessage = (event: MessageEvent) => {
    const { type, payload } = event.data;
    if (type === 'WALLPAPER_UPDATE') {
      setPrevImageUrl(imageUrl);
      setImageUrl(payload.imageUrl);
      setPrompt(payload.prompt);
      setDetailedPrompt(payload.detailedPrompt);
      setIsLoading(false);
    }
  };

  useEffect(() => {
    if ('BroadcastChannel' in window) {
      channelRef.current = new BroadcastChannel(`syncy-room-${syncRoom}`);
      channelRef.current.addEventListener('message', handleMessage);

      return () => {
        if (channelRef.current) {
          channelRef.current.removeEventListener('message', handleMessage);
          channelRef.current.close();
        }
      };
    }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [syncRoom, imageUrl]);
  
  useEffect(() => {
    const handleBeforeInstallPrompt = (e: Event) => {
      e.preventDefault();
      setDeferredPrompt(e);
    };
    window.addEventListener('beforeinstallprompt', handleBeforeInstallPrompt);
    const handleAppInstalled = () => setDeferredPrompt(null);
    window.addEventListener('appinstalled', handleAppInstalled);

    return () => {
      window.removeEventListener('beforeinstallprompt', handleBeforeInstallPrompt);
      window.removeEventListener('appinstalled', handleAppInstalled);
    };
  }, []);

  const broadcastUpdate = useCallback((newImageUrl: string, currentPrompt: string, newDetailedPrompt: string) => {
    if (channelRef.current) {
        channelRef.current.postMessage({
        type: 'WALLPAPER_UPDATE',
        payload: {
            imageUrl: newImageUrl,
            prompt: currentPrompt,
            detailedPrompt: newDetailedPrompt,
        },
        });
    }
  }, []);

  const updateWallpaper = useCallback((newImageUrl: string, currentPrompt: string, newDetailedPrompt: string) => {
      setPrevImageUrl(imageUrl);
      setImageUrl(newImageUrl);
      setPrompt(currentPrompt);
      setDetailedPrompt(newDetailedPrompt);
      setIsLoading(false);
      broadcastUpdate(newImageUrl, currentPrompt, newDetailedPrompt);
  }, [imageUrl, broadcastUpdate]);

  const toggleTheme = () => {
    setTheme(prevTheme => (prevTheme === 'light' ? 'dark' : 'light'));
  };

  const getWallpaperDimensions = useCallback(() => {
    const { innerWidth, innerHeight } = window;
    let targetWidth = innerWidth;
    let targetHeight = innerHeight;

    if (settings.aspectRatio !== 'auto') {
      const [ratioW, ratioH] = settings.aspectRatio.split(':').map(Number);
      if (innerWidth / innerHeight > ratioW / ratioH) {
        targetWidth = Math.round(innerHeight * (ratioW / ratioH));
      } else {
        targetHeight = Math.round(innerWidth * (ratioH / ratioW));
      }
    }
    return { width: Math.max(targetWidth, 800), height: Math.max(targetHeight, 600) };
  }, [settings.aspectRatio]);

  const fetchNewWallpaper = useCallback(async (currentPrompt: string) => {
    setIsLoading(true);
    try {
      const newDetailedPrompt = await generateWallpaperPrompt(currentPrompt);
      const { width, height } = getWallpaperDimensions();
      const newImageUrl = `https://picsum.photos/seed/${encodeURIComponent(newDetailedPrompt)}/${width}/${height}`;

      const img = new Image();
      img.src = newImageUrl;
      img.onload = () => updateWallpaper(newImageUrl, currentPrompt, newDetailedPrompt);
      img.onerror = () => {
        const fallbackUrl = `https://picsum.photos/${width}/${height}?random=${Date.now()}`;
        updateWallpaper(fallbackUrl, currentPrompt, "A beautiful fallback image");
      };
    } catch (error) {
      console.error("Failed to fetch new wallpaper:", error);
      const { width, height } = getWallpaperDimensions();
      const fallbackUrl = `https://picsum.photos/${width}/${height}?random=${Date.now()}`;
      updateWallpaper(fallbackUrl, currentPrompt, "A beautiful fallback image");
    }
  }, [getWallpaperDimensions, updateWallpaper]);
  
  const handleCustomUpload = (dataUrl: string) => {
    updateWallpaper(dataUrl, "Custom Upload", "Your uploaded image");
  };

  useEffect(() => {
    fetchNewWallpaper(prompt);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (settings.autoRefreshInterval > 0) {
      const intervalId = setInterval(() => {
        const randomThemes = ['ethereal galaxy', 'serene Japanese garden', 'minimalist desert landscape', 'cyberpunk city alley', 'tranquil waterfall'];
        const randomTheme = randomThemes[Math.floor(Math.random() * randomThemes.length)];
        fetchNewWallpaper(randomTheme);
      }, settings.autoRefreshInterval * 60 * 1000);
      return () => clearInterval(intervalId);
    }
  }, [settings.autoRefreshInterval, fetchNewWallpaper]);

  const handleGenerate = () => {
    if (prompt.trim()) {
      fetchNewWallpaper(prompt);
    }
  };
  
  const handleInstallClick = async () => {
    if (!deferredPrompt) return;
    deferredPrompt.prompt();
    const { outcome } = await deferredPrompt.userChoice;
    if (outcome === 'accepted') {
      console.log('User accepted the install prompt');
    }
    setDeferredPrompt(null);
  };

  return (
    <div className="relative w-screen h-screen overflow-hidden text-on-surface-light dark:text-on-surface-dark">
      <WallpaperDisplay imageUrl={imageUrl} prevImageUrl={prevImageUrl} isLoading={isLoading} />
      
      <header className="absolute top-0 left-0 right-0 p-4 flex justify-between items-center z-20">
        <h1 className="text-xl font-display font-medium text-white mix-blend-difference">Syncy</h1>
        <div className="flex items-center gap-2 p-1 bg-black/10 backdrop-blur-md rounded-full">
           {deferredPrompt && (
             <button onClick={handleInstallClick} title="Install App" aria-label="Install App" className="p-2 rounded-full text-white hover:bg-white/20 transition-colors">
                <InstallIcon />
            </button>
           )}
           <button onClick={toggleTheme} aria-label="Toggle theme" className="p-2 rounded-full text-white hover:bg-white/20 transition-colors">
              {theme === 'light' ? <MoonIcon /> : <SunIcon />}
          </button>
           <button onClick={() => setIsSyncModalOpen(true)} aria-label="Sync devices" className="p-2 rounded-full text-white hover:bg-white/20 transition-colors">
              <LinkIcon />
          </button>
           <button onClick={() => setIsSettingsOpen(true)} aria-label="Open settings" className="p-2 rounded-full text-white hover:bg-white/20 transition-colors">
              <SettingsIcon />
          </button>
        </div>
      </header>

      <ControlPanel 
        prompt={prompt} 
        setPrompt={setPrompt} 
        onGenerate={handleGenerate}
        onUpload={handleCustomUpload}
        isLoading={isLoading}
        detailedPrompt={detailedPrompt}
      />

      <SettingsModal 
        isOpen={isSettingsOpen} 
        onClose={() => setIsSettingsOpen(false)}
        settings={settings}
        onSettingsChange={setSettings}
      />
      <SyncModal 
        isOpen={isSyncModalOpen}
        onClose={() => setIsSyncModalOpen(false)}
        currentRoom={syncRoom}
        onRoomChange={handleRoomChange}
      />
    </div>
  );
};

export default App;