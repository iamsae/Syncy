
import React from 'react';
import { Settings, AspectRatio } from '../types';
import { CloseIcon } from './icons';

interface SettingsModalProps {
  isOpen: boolean;
  onClose: () => void;
  settings: Settings;
  onSettingsChange: (settings: Settings) => void;
}

const SettingsModal: React.FC<SettingsModalProps> = ({ isOpen, onClose, settings, onSettingsChange }) => {
  if (!isOpen) return null;

  const handleIntervalChange = (e: React.ChangeEvent<HTMLSelectElement>) => {
    onSettingsChange({ ...settings, autoRefreshInterval: parseInt(e.target.value, 10) });
  };
  
  const handleAspectRatioChange = (e: React.ChangeEvent<HTMLSelectElement>) => {
    onSettingsChange({ ...settings, aspectRatio: e.target.value as AspectRatio });
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 backdrop-blur-md" onClick={onClose}>
      <div 
        className="bg-slate-100 dark:bg-gray-900 text-slate-800 dark:text-slate-200 rounded-2xl shadow-2xl w-full max-w-md m-4 p-6 transition-all duration-300"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex justify-between items-center mb-6">
          <h2 className="text-2xl font-semibold">Settings</h2>
          <button onClick={onClose} className="p-2 rounded-full hover:bg-slate-200 dark:hover:bg-gray-700 transition-colors">
            <CloseIcon />
          </button>
        </div>

        <div className="space-y-6">
          <div>
            <label htmlFor="autoRefresh" className="block text-sm font-medium text-slate-600 dark:text-gray-400 mb-2">
              Auto-Refresh Wallpaper
            </label>
            <select
              id="autoRefresh"
              value={settings.autoRefreshInterval}
              onChange={handleIntervalChange}
              className="w-full p-3 bg-white dark:bg-gray-800 border border-slate-300 dark:border-gray-600 rounded-lg focus:outline-none focus:ring-2 focus:ring-indigo-500"
            >
              <option value="0">Off</option>
              <option value="1">Every 1 Minute</option>
              <option value="30">Every 30 Minutes</option>
              <option value="60">Every Hour</option>
              <option value="240">Every 4 Hours</option>
            </select>
          </div>

          <div>
            <label htmlFor="aspectRatio" className="block text-sm font-medium text-slate-600 dark:text-gray-400 mb-2">
              Device Aspect Ratio
            </label>
            <select
              id="aspectRatio"
              value={settings.aspectRatio}
              onChange={handleAspectRatioChange}
              className="w-full p-3 bg-white dark:bg-gray-800 border border-slate-300 dark:border-gray-600 rounded-lg focus:outline-none focus:ring-2 focus:ring-indigo-500"
            >
              <option value="auto">Auto (Fit to screen)</option>
              <option value="16:9">Laptop (16:9)</option>
              <option value="9:16">Phone (9:16)</option>
            </select>
          </div>
          
          <div className="p-4 bg-yellow-100 dark:bg-yellow-900/40 text-yellow-800 dark:text-yellow-200 rounded-lg text-sm">
            <h4 className="font-bold mb-1">Disclaimer</h4>
            <p>This is a web application and cannot change your device's actual system wallpaper due to browser security restrictions. To use, keep this page open or install it as a Progressive Web App (PWA) for a fullscreen experience.</p>
          </div>
        </div>
        
        <div className="mt-8 text-right">
          <button 
            onClick={onClose}
            className="bg-indigo-500 hover:bg-indigo-600 text-white font-semibold py-2 px-6 rounded-lg transition-all duration-200 active:scale-95"
          >
            Done
          </button>
        </div>
      </div>
    </div>
  );
};

export default SettingsModal;
