import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import type { Plugin } from 'vite';
import { defineConfig } from 'vitest/config';
import { productPage } from './productPage';

const file = (path: string) => fileURLToPath(new URL(path, import.meta.url));

// The page only ever calls its own address. Here Vite passes these on to the
// server, and on Vercel the rewrites in vercel.json do.
const target = process.env.UTTACHATHU_API ?? 'http://127.0.0.1:8000';
const proxy = { '/v1': { target, changeOrigin: true }, '/health': { target, changeOrigin: true } };

/** The front page is the product page that GitHub Pages also shows, with a way into the scanner. */
const front: Plugin = {
  name: 'product-page',
  transformIndexHtml: {
    order: 'pre',
    handler: (html, { filename }) =>
      filename === file('index.html').replaceAll('\\', '/')
        ? productPage(readFileSync(file('../docs/index.html'), 'utf8'))
        : html,
  },
};

export default defineConfig({
  appType: 'mpa',
  plugins: [react(), front],
  server: { proxy, fs: { allow: ['..'] } },
  preview: { proxy },
  build: { rolldownOptions: { input: [file('index.html'), file('app/index.html')] } },
  test: { include: ['test/**/*.test.ts'] },
});
