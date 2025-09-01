import React, { useRef } from 'react';
import { GenerateIcon, UploadIcon } from './icons';

interface ControlPanelProps {
  prompt: string;
  setPrompt: (prompt: string) => void;
  onGenerate: () => void;
  onUpload: (dataUrl: string) => void;
  isLoading: boolean;
  detailedPrompt: string;
}

const ControlPanel: React.FC<ControlPanelProps> = ({ prompt, setPrompt, onGenerate, onUpload, isLoading, detailedPrompt }) => {
  const fileInputRef = useRef<HTMLInputElement>(null);

  const handleKeyDown = (event: React.KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'Enter') {
      onGenerate();
    }
  };

  const handleUploadClick = () => {
    fileInputRef.current?.click();
  };

  const handleFileChange = (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (file) {
      const reader = new FileReader();
      reader.onload = (e) => {
        onUpload(e.target?.result as string);
      };
      reader.readAsDataURL(file);
    }
  };
    
  return (
    <footer className="absolute bottom-0 left-0 right-0 p-4 z-20 flex flex-col items-center">
      <div className="w-full max-w-2xl">
        <div className="flex items-center gap-2 bg-surface-container-light/80 dark:bg-surface-container-dark/80 backdrop-blur-lg rounded-full shadow-lg p-2 transition-colors duration-300">
          <button
            onClick={handleUploadClick}
            title="Upload Custom Wallpaper"
            className="flex-shrink-0 p-3 rounded-full text-on-surface-light/70 dark:text-on-surface-dark/70 hover:bg-black/10 dark:hover:bg-white/10 transition-colors"
            disabled={isLoading}
          >
            <UploadIcon />
          </button>
          <input
            type="text"
            value={prompt}
            onChange={(e) => setPrompt(e.target.value)}
            onKeyDown={handleKeyDown}
            placeholder="Describe a wallpaper..."
            className="flex-grow bg-transparent px-2 py-2 text-lg text-on-surface-light dark:text-on-surface-dark focus:outline-none placeholder:text-on-surface-light/50 dark:placeholder:text-on-surface-dark/50"
            disabled={isLoading}
          />
          <input
            type="file"
            ref={fileInputRef}
            onChange={handleFileChange}
            accept="image/*"
            className="hidden"
          />
          <button
            onClick={onGenerate}
            disabled={isLoading}
            className="flex-shrink-0 bg-primary-light dark:bg-primary-dark text-on-primary-light dark:text-on-primary-dark rounded-full p-4 shadow-md transition-all duration-200 hover:shadow-xl active:scale-95 focus:outline-none focus:ring-4 focus:ring-primary-light/50 dark:focus:ring-primary-dark/50 disabled:bg-opacity-70 disabled:cursor-not-allowed"
            aria-label="Generate new wallpaper"
          >
            <GenerateIcon />
          </button>
        </div>
        <p className="text-center text-sm text-white/90 mt-3 h-5 px-4 truncate transition-opacity duration-300" title={detailedPrompt}>
          {isLoading ? 'Generating with AI...' : (detailedPrompt || 'Enter a theme to begin.')}
        </p>
      </div>
    </footer>
  );
};

export default ControlPanel;