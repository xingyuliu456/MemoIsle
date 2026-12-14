import { defineConfig } from 'vitest/config';

export default defineConfig({
  esbuild: {
    include: /\.[cm]?[jt]sx?$|\.ets$/,
    loader: 'ts'
  },
  resolve: {
    extensions: ['.mts', '.ts', '.ets', '.mjs', '.js', '.json']
  },
  test: {
    environment: 'node'
  }
});
