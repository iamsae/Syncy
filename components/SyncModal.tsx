import React, { useState, useEffect } from 'react';
import { CloseIcon } from './icons';

interface SyncModalProps {
  isOpen: boolean;
  onClose: () => void;
}

const generateSyncId = () => Math.random().toString(36).substring(2, 8).toUpperCase();

const SyncModal: React.FC<SyncModalProps> = ({ isOpen, onClose }) => {
  const [syncId, setSyncId] = useState('');
  const [remoteId, setRemoteId] = useState('');
  const [copyButtonText, setCopyButtonText] = useState('Copy');

  useEffect(() => {
    if (isOpen) {
      let localId = localStorage.getItem('syncwallpaper-sync-id');
      if (!localId) {
        localId = generateSyncId();
        localStorage.setItem('syncwallpaper-sync-id', localId);
      }
      setSyncId(localId);
      setCopyButtonText('Copy'); // Reset button text when modal opens
    }
  }, [isOpen]);

  if (!isOpen) return null;

  const handleConnect = () => {
    if (remoteId.trim()) {
      alert(`Connecting to room: ${remoteId}. This feature requires a backend to be fully functional.`);
      // In a real application, you would connect to a service like Firebase
      // using remoteId as the channel/room name to sync data.
      onClose();
    }
  };
  
  const handleCopyId = () => {
    navigator.clipboard.writeText(syncId).then(() => {
      setCopyButtonText('Copied!');
      setTimeout(() => setCopyButtonText('Copy'), 2000);
    });
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 backdrop-blur-md" onClick={onClose} role="dialog" aria-modal="true" aria-labelledby="sync-modal-title">
      <div 
        className="bg-slate-100 dark:bg-gray-900 text-slate-800 dark:text-slate-200 rounded-2xl shadow-2xl w-full max-w-md m-4 p-6"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex justify-between items-center mb-6">
          <h2 id="sync-modal-title" className="text-2xl font-semibold">Sync Devices</h2>
          <button onClick={onClose} aria-label="Close sync modal" className="p-2 rounded-full hover:bg-slate-200 dark:hover:bg-gray-700 transition-colors">
            <CloseIcon />
          </button>
        </div>

        <div className="space-y-6">
            <div>
                <label htmlFor="your-sync-id" className="block text-sm font-medium text-slate-600 dark:text-gray-400 mb-2">
                Your Sync ID
                </label>
                <div className="flex items-center gap-2">
                    <input
                        id="your-sync-id"
                        type="text"
                        readOnly
                        value={syncId}
                        className="w-full p-3 bg-white dark:bg-gray-800 border border-slate-300 dark:border-gray-600 rounded-lg select-all"
                    />
                    <button onClick={handleCopyId} className="p-3 bg-indigo-500 hover:bg-indigo-600 text-white rounded-lg w-24 transition-colors">{copyButtonText}</button>
                </div>
                <p className="text-xs text-slate-500 dark:text-gray-400 mt-1">Share this ID with your other device to sync wallpapers.</p>
            </div>
          
            <div>
                <label htmlFor="remoteId" className="block text-sm font-medium text-slate-600 dark:text-gray-400 mb-2">
                Enter Another Device's Sync ID
                </label>
                <div className="flex items-center gap-2">
                    <input
                        id="remoteId"
                        type="text"
                        value={remoteId}
                        onChange={(e) => setRemoteId(e.target.value.toUpperCase())}
                        placeholder="ABCDEF"
                        className="w-full p-3 bg-white dark:bg-gray-800 border border-slate-300 dark:border-gray-600 rounded-lg focus:outline-none focus:ring-2 focus:ring-indigo-500"
                    />
                    <button onClick={handleConnect} className="p-3 bg-green-500 hover:bg-green-600 text-white rounded-lg w-28">Connect</button>
                </div>
            </div>

            <div className="p-4 bg-blue-100 dark:bg-blue-900/40 text-blue-800 dark:text-blue-200 rounded-lg text-sm">
                <h4 className="font-bold mb-1">How Sync Works (Preview)</h4>
                <p>This is a preview of the cross-device sync feature. True real-time synchronization requires a cloud service (like Firebase) to relay messages between devices. The UI is ready, but the backend connection is not implemented in this demo.</p>
            </div>
        </div>
      </div>
    </div>
  );
};

export default SyncModal;
