import { createApp } from 'vue'
import { initTheme } from '@thekestongroup/ui'
import App from './App.vue'
import { i18n } from './i18n'
import { reloadOnStaleBuild } from './lib/staleBuild'
import { router } from './router'
import './style.css'

reloadOnStaleBuild(router)
// Light, dark or the device's setting: the person's saved choice (Footer).
initTheme()

createApp(App).use(router).use(i18n).mount('#app')
