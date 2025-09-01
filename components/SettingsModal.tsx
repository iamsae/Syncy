import React, { useState, useEffect, useCallback } from 'react';
import { Settings, AspectRatio } from '../types';
import { CloseIcon } from './icons';

interface SettingsModalProps {
  isOpen: boolean;
  onClose: () => void;
  settings: Settings;
  onSettingsChange: (settings: Settings) => void;
}

type SyncStatus = 'unsupported' | 'disabled' | 'enabled' | 'denied';

const SettingsModal: React.FC<SettingsModalProps> = ({ isOpen, onClose, settings, onSettingsChange }) => {
  const [isRendered, setIsRendered] = useState(false);
  const [syncStatus, setSyncStatus] = useState<SyncStatus>('disabled');

  const checkSyncStatus = useCallback(async () => {
    if (!('serviceWorker' in navigator) || !('PeriodicSyncManager' in window)) {
      setSyncStatus('unsupported');
      return;
    }
    const registration = await navigator.serviceWorker.ready;
    // @ts-ignore
    const tags = await registration.periodicSync.getTags();
    // @ts-ignore
    if (tags.includes('update-wallpaper')) {
      const notifPermission = await navigator.permissions.query({name: 'notifications'});
      if (notifPermission.state === 'granted') {
        setSyncStatus('enabled');
      } else if (notifPermission.state === 'denied') {
        setSyncStatus('denied');
      } else {
         setSyncStatus('disabled'); // Prompt was dismissed
      }
    } else {
      setSyncStatus('disabled');
    }
  }, []);
  
  useEffect(() => {
    if (isOpen) {
      setIsRendered(true);
      checkSyncStatus();
    }
  }, [isOpen, checkSyncStatus]);

  const handleAnimationEnd = () => {
    if (!isOpen) {
      setIsRendered(false);
    }
  };

  const enableBackgroundSync = async () => {
    const registration = await navigator.serviceWorker.ready;
    try {
        // @ts-ignore
        await registration.periodicSync.register('update-wallpaper', {
            minInterval: 6 * 60 * 60 * 1000, // 6 hours
        });
        
        const permission = await Notification.requestPermission();
        if (permission === 'granted') {
            setSyncStatus('enabled');
        } else if (permission === 'denied') {
            setSyncStatus('denied');
        } else {
            setSyncStatus('disabled');
        }
    } catch (e) {
        console.error('Periodic Sync could not be registered!', e);
        setSyncStatus('unsupported');
    }
  };

  const handleIntervalChange = (e: React.ChangeEvent<HTMLSelectElement>) => {
    onSettingsChange({ ...settings, autoRefreshInterval: parseInt(e.target.value, 10) });
  };
  
  const handleAspectRatioChange = (e: React.ChangeEvent<HTMLSelectElement>) => {
    onSettingsChange({ ...settings, aspectRatio: e.target.value as AspectRatio });
  };

  if (!isRendered) {
    return null;
  }

  const renderSyncButton = () => {
    switch(syncStatus) {
      case 'enabled':
        return <p className="text-sm text-green-600 dark:text-green-400">Background refresh is active.</p>;
      case 'disabled':
        return <button onClick={enableBackgroundSync} className="text-sm font-medium text-primary-light dark:text-primary-dark">Enable Background Refresh</button>;
      case 'denied':
        return <p className="text-sm text-red-600 dark:text-red-400">Notifications are blocked in your browser settings.</p>;
      case 'unsupported':
        return <p className="text-sm text-on-surface-light/70 dark:text-on-surface-dark/70">Your browser does not support this feature.</p>;
    }
  };

  return (
    <div 
      className={`fixed inset-0 z-50 flex items-center justify-center bg-scrim-light/50 dark:bg-scrim-dark/50 ${isOpen ? 'modal-backdrop' : 'modal-backdrop-out'}`} 
      onClick={onClose}
      onAnimationEnd={handleAnimationEnd}
    >
      <div 
        className={`bg-surface-container-light dark:bg-surface-container-dark text-on-surface-light dark:text-on-surface-dark rounded-3xl shadow-2xl w-full max-w-md m-4 p-6 transition-all duration-300 ${isOpen ? 'modal-content' : 'modal-content-out'}`}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex justify-between items-center mb-6">
          <h2 className="text-2xl font-display">Settings</h2>
          <button onClick={onClose} className="p-2 rounded-full hover:bg-black/10 dark:hover:bg-white/10 transition-colors">
            <CloseIcon />
          </button>
        </div>

        <div className="space-y-6">
          <div>
            <label htmlFor="autoRefresh" className="block text-sm font-medium text-on-surface-light/70 dark:text-on-surface-dark/70 mb-2">
              Auto-Refresh (while app is open)
            </label>
            <select
              id="autoRefresh"
              value={settings.autoRefreshInterval}
              onChange={handleIntervalChange}
              className="w-full p-3 bg-surface-light dark:bg-surface-dark border border-outline-light dark:border-outline-dark rounded-lg focus:outline-none focus:ring-2 focus:ring-primary-light dark:focus:ring-primary-dark"
            >
              <option value="0">Off</option>
              <option value="1">Every 1 Minute</option>
              <option value="30">Every 30 Minutes</option>
              <option value="60">Every Hour</option>
              <option value="240">Every 4 Hours</option>
            </select>
          </div>

          <div>
            <label htmlFor="aspectRatio" className="block text-sm font-medium text-on-surface-light/70 dark:text-on-surface-dark/70 mb-2">
              Device Aspect Ratio
            </label>
            <select
              id="aspectRatio"
              value={settings.aspectRatio}
              onChange={handleAspectRatioChange}
              className="w-full p-3 bg-surface-light dark:bg-surface-dark border border-outline-light dark:border-outline-dark rounded-lg focus:outline-none focus:ring-2 focus:ring-primary-light dark:focus:ring-primary-dark"
            >
              <option value="auto">Auto (Fit to screen)</option>
              <option value="16:9">Laptop (16:9)</option>
              <option value="9:16">Phone (9:16)</option>
            </select>
          </div>
          
          <div className="p-4 bg-surface-container-high dark:bg-surface-container-high/50 rounded-xl text-sm">
            <h3 className="font-medium mb-1">Background Refresh</h3>
            <p className="text-xs text-on-surface-light/80 dark:text-on-surface-dark/80 mb-2">Get a notification when a new wallpaper is ready, even when the app is closed.</p>
            {renderSyncButton()}
          </div>
          
          <div className="p-4 bg-primary-container-light/50 dark:bg-primary-container-dark/30 text-on-primary-container-light dark:text-on-primary-container-dark rounded-xl text-sm">
            <p><strong className="font-medium">Disclaimer:</strong> As a web application, Syncy cannot change your device's actual system wallpaper. Background Refresh will fetch new content and notify you. To use the wallpaper, keep this app open or installed as a PWA.</p>
          </div>
        </div>
        
        <div className="mt-8 text-right">
          <button 
            onClick={onClose}
            className="bg-primary-light dark:bg-primary-dark text-on-primary-light dark:text-on-primary-dark font-medium py-2 px-6 rounded-full transition-all duration-200 hover:shadow-lg active:scale-95"
          >
            Done
          </button>
        </div>
      </div>
    </div>
  );
};

export default SettingsModal;