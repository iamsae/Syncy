
export type Theme = 'light' | 'dark';
export type AspectRatio = '16:9' | '9:16' | 'auto';

export interface Settings {
  autoRefreshInterval: number; // in minutes, 0 for off
  aspectRatio: AspectRatio;
}
