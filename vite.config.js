import path from 'node:path'
import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig, loadEnv } from 'vite'
import { checkDataMode, checkLiveFiles, filesIn, pageDescription } from './scripts/data-mode.mjs'

// https://vite.dev/config/
export default defineConfig(({ command, mode }) => {
  // Demo or live: stops here when the choice or a value is wrong.
  const { NETLIFY, GITHUB_ACTIONS } = process.env
  const env = { ...loadEnv(mode, import.meta.dirname, 'VITE_'), NETLIFY, GITHUB_ACTIONS }
  const data = checkDataMode({ command, env })

  const dataPlugin = {
    name: 'cio-data',
    transformIndexHtml: (html) => html.replace('%PAGE_DESCRIPTION%', pageDescription(data)),
    generateBundle(_, files) {
      if (data !== 'live') return
      checkLiveFiles(files)
      checkLiveFiles(filesIn(path.resolve(import.meta.dirname, 'public')))
    },
  }

  return {
    plugins: [react(), tailwindcss(), dataPlugin],
    // The app always reads "demo" or "live", also when `npm run dev` had no value.
    define: { 'import.meta.env.VITE_DATA': JSON.stringify(data) },
    build: {
      rolldownOptions: {
        // The page that shows every sign-in screen with fake data goes with the
        // demo only, never with the live site.
        input: data === 'demo' ? ['index.html', 'ecrans-connexion.html'] : ['index.html'],
      },
    },
    resolve: {
      alias: {
        '#site': path.resolve(import.meta.dirname, data === 'live' ? './src/LiveSite.jsx' : './src/App.jsx'),
        // "@/components/..." means "src/components/..."
        '@': path.resolve(import.meta.dirname, './src'),
      },
    },
  }
})
