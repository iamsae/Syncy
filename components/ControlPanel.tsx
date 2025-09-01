
import React from 'react';
import { GenerateIcon } from './icons';

interface ControlPanelProps {
  prompt: string;
  setPrompt: (prompt: string) => void;
  onGenerate: () => void;
  isLoading: boolean;
  detailedPrompt: string;
}

const ControlPanel: React.FC<ControlPanelProps> = ({ prompt, setPrompt, onGenerate, isLoading, detailedPrompt }) => {
  const handleKeyDown = (event: React.KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'Enter') {
      onGenerate();
    }
  };
    
  return (
    <footer className="absolute bottom-0 left-0 right-0 p-4 z-20 flex flex-col items-center">
      <div className="w-full max-w-xl">
        <div className="flex items-center bg-slate-100/80 dark:bg-gray-900/80 backdrop-blur-lg rounded-full shadow-lg p-2 transition-colors duration-300">
          <input
            type="text"
            value={prompt}
            onChange={(e) => setPrompt(e.target.value)}
            onKeyDown={handleKeyDown}
            placeholder="Describe a wallpaper theme..."
            className="flex-grow bg-transparent px-4 py-2 text-slate-800 dark:text-slate-200 focus:outline-none placeholder:text-slate-500 dark:placeholder:text-gray-400"
            disabled={isLoading}
          />
          <button
            onClick={onGenerate}
            disabled={isLoading}
            className="flex-shrink-0 bg-indigo-500 hover:bg-indigo-600 disabled:bg-indigo-400 disabled:cursor-not-allowed text-white rounded-full p-3 transition-all duration-200 active:scale-95 focus:outline-none focus:ring-2 focus:ring-indigo-400"
          >
            <GenerateIcon />
          </button>
        </div>
        <p className="text-center text-xs text-white/80 mt-2 h-4 px-4 truncate transition-opacity duration-300" title={detailedPrompt}>
          {isLoading ? 'Generating with AI...' : (detailedPrompt || 'Enter a theme to begin.')}
        </p>
      </div>
    </footer>
  );
};

export default ControlPanel;
