import { defineConfig } from 'vite';
import path from 'node:path';

export default defineConfig({
  base: './',
  build: {
    outDir: path.resolve(__dirname, '../entry/src/main/resources/rawfile/renderer'),
    emptyOutDir: true,
    target: 'es2020',
    assetsInlineLimit: 4096,
    rollupOptions: {
      input: {
        index: path.resolve(__dirname, 'index.html'),
        live: path.resolve(__dirname, 'live.html'),
        graph: path.resolve(__dirname, 'graph.html')
      }
    }
  }
});
