import path from 'node:path'
import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig, loadEnv } from 'vite'
import { checkDataMode } from './scripts/data-mode.mjs'

// https://vite.dev/config/
export default defineConfig(({ command, mode }) => {
  // Demo or live: stops here when the choice or a value is wrong.
  const { NETLIFY, GITHUB_ACTIONS } = process.env
  const env = { ...loadEnv(mode, import.meta.dirname, 'VITE_'), NETLIFY, GITHUB_ACTIONS }
  const data = checkDataMode({ command, env })

  return {
    plugins: [react(), tailwindcss()],
    // The app always reads "demo" or "live", also when `npm run dev` had no value.
    define: { 'import.meta.env.VITE_DATA': JSON.stringify(data) },
    resolve: {
      alias: {
        // "@/components/..." means "src/components/..."
        '@': path.resolve(import.meta.dirname, './src'),
      },
    },
  }
})
