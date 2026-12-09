import { currentLocale } from '../i18n'
import type { LocalText } from './api'

/**
 * An app's own text (its settings' titles and so on) in the language Keston
 * Admin is showing: that language exactly (en-GB), then the same language
 * anywhere (en), then English, then whatever the app gave.
 */
export function localText(text: LocalText | undefined, locale = currentLocale()): string {
  if (!text) return ''
  if (text[locale]) return text[locale]
  const lang = locale.split('-')[0]!.toLowerCase()
  const same = Object.keys(text).find((k) => k.split('-')[0]!.toLowerCase() === lang)
  if (same) return text[same]!
  for (const k of ['en-GB', 'en', 'en-US']) if (text[k]) return text[k]
  return Object.values(text)[0] ?? ''
}
