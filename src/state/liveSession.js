import { createSupabaseClient, memoryStorage, sessionStorageOn } from '../lib/supabaseClient.js'
import { browserStorage } from '../lib/theme.js'
import { createSession } from './session.js'

// The live app's session, on the Supabase project this site was built for.
export const createLiveSession = () =>
  createSession({
    storage: sessionStorageOn(browserStorage() ?? memoryStorage(), browserStorage('sessionStorage') ?? memoryStorage()),
    makeClient: (storage) =>
      createSupabaseClient({
        url: import.meta.env.VITE_SUPABASE_URL,
        key: import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY,
        storage,
      }),
  })
