// Starts the app in the browser.
import { createInertiaApp } from '@inertiajs/svelte'
import { resolve } from './pages'

import.meta.glob('/web/app.css', { eager: true })

createInertiaApp({ resolve, progress: { delay: 200, color: 'currentColor' } })
