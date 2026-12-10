/// <reference types="vitest/config" />
import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react(), tailwindcss()],
  server: {
    // Listen on all interfaces so the dev server is reachable from outside its container.
    host: '0.0.0.0',
    port: 5173,
    // Same-origin /api calls from the browser are forwarded to Rails, so no CORS setup is needed.
    proxy: { '/api': 'http://backend:3000' },
  },
  // Component tests render into a simulated browser DOM.
  test: { environment: 'jsdom' },
})
