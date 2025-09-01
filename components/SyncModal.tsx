import React, { useState, useEffect } from 'react';
import { CloseIcon } from './icons';

interface SyncModalProps {
  isOpen: boolean;
  onClose: () => void;
  currentRoom: string;
  onRoomChange: (newRoom: string) => void;
}

const SyncModal: React.FC<SyncModalProps> = ({ isOpen, onClose, currentRoom, onRoomChange }) => {
  const [roomInput, setRoomInput] = useState(currentRoom);
  const [isRendered, setIsRendered] = useState(false);

  useEffect(() => {
    if (isOpen) {
      setIsRendered(true);
      setRoomInput(currentRoom);
    }
  }, [isOpen, currentRoom]);

  const handleAnimationEnd = () => {
    if (!isOpen) {
      setIsRendered(false);
    }
  };

  const handleJoinRoom = () => {
    onRoomChange(roomInput);
    onClose();
  };

  const handleKeyDown = (event: React.KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'Enter') {
      handleJoinRoom();
    }
  };

  if (!isRendered) {
    return null;
  }

  return (
    <div 
      className={`fixed inset-0 z-50 flex items-center justify-center bg-scrim-light/50 dark:bg-scrim-dark/50 ${isOpen ? 'modal-backdrop' : 'modal-backdrop-out'}`} 
      onClick={onClose} 
      onAnimationEnd={handleAnimationEnd}
      role="dialog" 
      aria-modal="true" 
      aria-labelledby="sync-modal-title"
    >
      <div 
        className={`bg-surface-container-light dark:bg-surface-container-dark text-on-surface-light dark:text-on-surface-dark rounded-3xl shadow-2xl w-full max-w-md m-4 p-6 ${isOpen ? 'modal-content' : 'modal-content-out'}`}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex justify-between items-center mb-6">
          <h2 id="sync-modal-title" className="text-2xl font-display">Sync Devices</h2>
          <button onClick={onClose} aria-label="Close sync modal" className="p-2 rounded-full hover:bg-black/10 dark:hover:bg-white/10 transition-colors">
            <CloseIcon />
          </button>
        </div>

        <div className="space-y-6">
            <div>
                <p className="text-sm text-on-surface-light/80 dark:text-on-surface-dark/80 mb-4">
                    Enter a room name to sync wallpapers with other devices. Any device in the same room will stay in sync.
                </p>
                <label htmlFor="room-name" className="block text-sm font-medium text-on-surface-light/70 dark:text-on-surface-dark/70 mb-2">
                Sync Room Name
                </label>
                <div className="flex items-center gap-2">
                    <input
                        id="room-name"
                        type="text"
                        value={roomInput}
                        onChange={(e) => setRoomInput(e.target.value)}
                        onKeyDown={handleKeyDown}
                        placeholder="e.g., my-devices"
                        className="w-full p-3 bg-surface-light dark:bg-surface-dark border border-outline-light dark:border-outline-dark rounded-lg focus:outline-none focus:ring-2 focus:ring-primary-light dark:focus:ring-primary-dark"
                    />
                </div>
            </div>

            <div className="p-4 bg-primary-container-light/50 dark:bg-primary-container-dark/30 text-on-primary-container-light dark:text-on-primary-container-dark rounded-xl text-sm">
                <p><strong className="font-medium">How Sync Works (Preview):</strong> True real-time synchronization requires a cloud service (like Firebase). This demo syncs tabs on the same browser but the UI is ready for a full backend integration.</p>
            </div>
        </div>
        
        <div className="mt-8 flex justify-end gap-2">
            <button 
                onClick={onClose}
                className="font-medium text-primary-light dark:text-primary-dark py-2 px-6 rounded-full hover:bg-primary-light/10 dark:hover:bg-primary-dark/10 transition-colors"
            >
                Cancel
            </button>
            <button 
                onClick={handleJoinRoom}
                className="bg-primary-light dark:bg-primary-dark text-on-primary-light dark:text-on-primary-dark font-medium py-2 px-6 rounded-full transition-all duration-200 hover:shadow-lg active:scale-95"
            >
                Join Room
            </button>
        </div>
      </div>
    </div>
  );
};

export default SyncModal;