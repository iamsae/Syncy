
import React from 'react';

interface WallpaperDisplayProps {
  imageUrl: string;
  isLoading: boolean;
}

const WallpaperDisplay: React.FC<WallpaperDisplayProps> = ({ imageUrl, isLoading }) => {
  return (
    <>
      <div 
        className="fixed inset-0 bg-cover bg-center transition-all duration-1000 z-0"
        style={{ backgroundImage: `url(${imageUrl})`, filter: isLoading ? 'blur(20px)' : 'blur(0px)', transform: isLoading ? 'scale(1.1)' : 'scale(1)' }}
      >
        <div className="absolute inset-0 bg-black/10"></div>
      </div>
      
      {isLoading && (
        <div className="fixed inset-0 z-10 flex items-center justify-center bg-black/30 backdrop-blur-sm">
          <div className="w-16 h-16 border-4 border-white/20 border-t-white rounded-full animate-spin"></div>
        </div>
      )}
    </>
  );
};

export default WallpaperDisplay;
