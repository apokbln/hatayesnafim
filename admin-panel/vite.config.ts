import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// Yönetim paneli /panel altında yayınlanır; kök (/) herkese açık tanıtım sayfasıdır (site/).
export default defineConfig({
  base: '/panel/',
  plugins: [react()],
  build: { outDir: 'dist/panel', chunkSizeWarningLimit: 1500 },
});
