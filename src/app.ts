import { createApp } from 'vue'
import { initTheme } from '@thekestongroup/ui'
import App from './App.vue'
import { i18n } from './i18n'
import './lib/install' // catch the browser's install prompt early
import { startPWA } from './lib/pwa'
import { reloadOnStaleBuild } from './lib/staleBuild'
import { followPage, watchStatusBar } from './lib/statusBar'
import { router } from './router'
import './style.css'

reloadOnStaleBuild(router)
// Light, dark or the device's setting: the person's saved choice (Footer).
initTheme()

createApp(App).use(router).use(i18n).mount('#app')
startPWA((key) => i18n.global.t(key))
watchStatusBar((fn) => router.afterEach(() => fn()))
void router.isReady().then(() => setTimeout(followPage, 50))
