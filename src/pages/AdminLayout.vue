<script setup lang="ts">
import { Activity, AppWindow, BellRing, Globe, CreditCard, Gauge, House, Inbox, KeyRound, LifeBuoy, ListChecks, Lock, Megaphone, Palette, ScrollText, Settings, ShieldCheck, Smartphone, UserRound, Users, UsersRound, WifiOff } from '@lucide/vue'
import {
  Alert,
  AppShell,
  Button,
  Card,
  EmptyState,
  NotificationPane,
  Spinner,
  createNotifications,
  formatDateTime,
  Link,
  type Notifications,
  type AppLauncherApp,
  type SidebarSection,
} from '@thekestongroup/ui'
import { computed, onMounted, onUnmounted, ref, shallowRef, watch } from 'vue'
import { RouterLink, RouterView, useRoute, useRouter } from 'vue-router'
import InstallApp from '../components/InstallApp.vue'
import PromptsPopup from '../components/PromptsPopup.vue'
import { installed, offerInstall } from '../lib/install'
import {
  ApiError,
  api,
  loadMe,
  type AdminNotification,
  type Me,
  type MyOrganisation,
  type Organisation,
  type PermissionId,
  type Prompts,
} from '../lib/api'
import { loginHintFor, signOut, switchUser } from '../lib/auth'
import { pendingRequests, refreshRequestCount } from '../lib/requests'
import { activeIncidents, loadHealth, loadMessages, unreadMessages } from '../lib/platform'
import { I18nT, useI18n } from 'vue-i18n'

// Keston Admin's mark beside its name in the header (white in dark mode).
// public/brand also has the app icon, which Keston ID shows when signing in.
// In colour in light and dark mode.
const brandLogo = '/brand/admin-logo.svg'

const { t } = useI18n()

// The footer's name, version and build: the last two are put in at build time (see vite.config.ts).
const footer = computed(() => ({ appName: t('layout.appName'), version: __APP_VERSION__, build: __APP_BUILD__ || undefined }))

/**
 * Every Keston Admin page: the Keston header (with the notifications bell),
 * and a sidebar with Organisations (Keston support) and the organisation
 * being looked at.
 */
const route = useRoute()
const router = useRouter()
const me = ref<Me>()

// The launcher: the apps this account can use (Keston ID decides). Just
// Keston Admin until they load, or if they can't.
const ownApp: AppLauncherApp = { id: 'admin', label: 'Keston Admin', href: '/', icon: 'admin' }
const launcherApps = ref<AppLauncherApp[]>()
async function loadLauncher() {
  launcherApps.value = await api
    .launcher()
    .then((list) =>
      list.map((a) => ({ id: a.id, label: a.label, href: a.href, icon: a.icon ?? (a.logoUrl ? { light: a.logoUrl } : undefined), signsIn: a.signsIn })),
    )
    .catch(() => undefined)
}
const error = ref<string>()
const offline = ref(false)
const retry = () => location.reload()

// ── Notifications (support requests, lockout procedure…), from Keston ID ────

const notifications = shallowRef<Notifications>(createNotifications())
let lastIds = ''

function toInput(n: AdminNotification) {
  return {
    id: n.id,
    type: n.type,
    title: n.title,
    description: n.body,
    createdAt: new Date(n.createdAt),
    read: !!n.readAt,
    action: n.link
      ? {
          label: t('common.open'),
          // Invitations are answered in the pop-up.
          onSelect: () => (n.link === '/invitations' ? (showPrompts.value = true) : router.push(n.link)),
        }
      : undefined,
  }
}

async function loadNotifications() {
  const list = await api.notifications().catch(() => undefined)
  if (!list) return
  const ids = list.map((n) => n.id + (n.readAt ? 'r' : '')).join()
  if (ids === lastIds) return
  lastIds = ids
  notifications.value = createNotifications(list.map(toInput))
}

// Opening the bell marks them read; Clear all clears them in Keston ID too.
watch(
  () => notifications.value.paneOpen,
  (open) => {
    if (open && notifications.value.unreadCount.value > 0) api.readNotifications().catch(() => {})
  },
)
watch(
  () => notifications.value.items.length,
  (n, before) => {
    if (n === 0 && before > 0) api.clearNotifications().then(() => (lastIds = '')).catch(() => {})
  },
)

// ── Guest invitations and account moves: a one-time pop-up ──────────────────

const prompts = ref<Prompts>({ guestInvitations: [], moveRequests: [] })
const showPrompts = ref(false)
async function loadPrompts() {
  const p = await api.prompts().catch(() => undefined)
  if (p) prompts.value = p
}
async function answered() {
  await Promise.all([loadPrompts(), loadNotifications(), loadMine()])
  // Your organisations or your own account may have changed.
  org.value = orgId.value ? await api.organisation(orgId.value).catch(() => undefined) : undefined
}

// The organisations you can open (home, and guest in): whether you can use
// Keston Admin at all. You choose which one in Keston ID's account chooser.
const mine = ref<MyOrganisation[]>([])
async function loadMine() {
  mine.value = (await api.myOrganisations().catch(() => undefined))?.organisations ?? []
}

let timer: ReturnType<typeof setInterval> | undefined
onMounted(async () => {
  try {
    const loaded = await loadMe()
    // /v1/me answers for everyone; Keston Admin is for people with a
    // permission in their organisation, in one they're a guest in, and
    // Keston staff.
    me.value = loaded
    await Promise.all([loadMine(), loadPrompts()])
    if (!loaded.platformAdmin && !loaded.permissions.length && !mine.value.some((o) => o.canManage)) {
      // Not an admin anywhere (their invitations are on their Keston ID account page).
      error.value = t('layout.notAnAdmin')
      me.value = undefined
      return
    }
    await Promise.all([loadNotifications(), loadHealth(), loadMessages(orgId.value), loadLauncher()])
    timer = setInterval(() => {
      loadNotifications()
      loadPrompts()
      if (orgId.value && pendingRequests.value >= 0 && org.value?.permissions?.some((p) => p === 'apps.manage' || p === 'users.licences'))
        refreshRequestCount(orgId.value)
      loadHealth()
      loadMessages(orgId.value)
    }, 60_000)
  } catch (e) {
    if (!(e instanceof ApiError && e.code === 'signed_out')) {
      offline.value = e instanceof TypeError || !navigator.onLine
      error.value = offline.value ? t('layout.offlineDescription') : e instanceof Error ? e.message : String(e)
      if (offline.value) window.addEventListener('online', () => location.reload(), { once: true })
    }
  }
})
onUnmounted(() => clearInterval(timer))

// ── Sidebar ─────────────────────────────────────────────────────────────────

// The organisation in the URL, otherwise the one you chose in Keston ID's
// account chooser (your own, or one you're a guest in), for the sidebar.
const orgId = computed(
  () =>
    (route.params.orgId as string | undefined) ??
    (me.value?.activeOrganisation.kind === 'guest'
      ? me.value.activeOrganisation.id
      : me.value && (me.value.platformAdmin || me.value.permissions.length)
        ? me.value.organisation.id
        : mine.value.find((o) => o.canManage)?.id),
)
const org = ref<Organisation>()
watch(
  orgId,
  async (id) => {
    org.value = id ? await api.organisation(id).catch(() => undefined) : undefined
    pendingRequests.value = 0
    if (id && (org.value?.permissions?.includes('apps.manage') || org.value?.permissions?.includes('users.licences'))) refreshRequestCount(id)
    if (me.value) void loadMessages(id)
  },
  { immediate: true },
)

const installing = ref(false)

const nav = computed<SidebarSection[]>(() => {
  const sections: SidebarSection[] = []
  const active = (to: string, exact = true) => (exact ? route.path === to : route.path.startsWith(to))
  const id = orgId.value
  if (id) {
    const base = `/organisations/${id}`
    const items: SidebarSection['items'] = [{ label: t('nav.overview'), icon: House, to: base, active: active(base) }]
    // The rest, by what you can do here (Keston support: through a support account).
    const can = (p: PermissionId) => !!org.value?.permissions?.includes(p)
    if (can('users.view')) items.push({ label: t('nav.users'), icon: Users, to: `${base}/users`, active: active(`${base}/users`, false) })
    if (can('users.view'))
      items.push({ label: t('nav.groups'), icon: UsersRound, to: `${base}/groups`, active: active(`${base}/groups`, false) })
    if (can('apps.manage')) items.push({ label: t('nav.apps'), icon: AppWindow, to: `${base}/apps`, active: active(`${base}/apps`) })
    if (can('apps.manage') || can('users.licences'))
      items.push({
        label: t('nav.appRequests'),
        icon: Inbox,
        to: `${base}/app-requests`,
        active: active(`${base}/app-requests`),
        ...(pendingRequests.value ? { badge: pendingRequests.value, badgeColor: 'red' as const } : {}),
      })
    if (can('policy.manage'))
      items.push({ label: t('nav.passwordPolicy'), icon: KeyRound, to: `${base}/password-policy`, active: active(`${base}/password-policy`) })
    if (can('policy.manage'))
      items.push({
        label: t('nav.security'),
        icon: ShieldCheck,
        children: [
          { label: t('nav.securityOverview'), icon: Gauge, to: `${base}/security/overview`, active: active(`${base}/security/overview`) },
          { label: t('nav.securityAlerts'), icon: BellRing, to: `${base}/security/alerts`, active: active(`${base}/security/alerts`) },
          { label: t('nav.mfaSettings'), icon: ShieldCheck, to: `${base}/security/mfa`, active: active(`${base}/security/mfa`) },
          { label: t('nav.conditionalAccess'), icon: Lock, to: `${base}/security/conditional-access`, active: active(`${base}/security/conditional-access`) },
          { label: t('nav.guestSettings'), icon: Users, to: `${base}/security/guests`, active: active(`${base}/security/guests`) },
        ],
      })
    if (can('settings.manage') || me.value?.platformAdmin)
      items.push({ label: t('nav.domains'), icon: Globe, to: `${base}/settings/domains`, active: active(`${base}/settings/domains`) })
    if (can('settings.manage'))
      items.push({
        label: t('nav.settings'),
        icon: Settings,
        children: [
          { label: t('nav.settingsGeneral'), icon: Settings, to: `${base}/settings`, active: active(`${base}/settings`) },
          { label: t('nav.userAttributes'), icon: ListChecks, to: `${base}/settings/user-attributes`, active: active(`${base}/settings/user-attributes`) },
          { label: t('nav.branding'), icon: Palette, to: `${base}/settings/branding`, active: active(`${base}/settings/branding`) },
        ],
      })
    if (can('reports.view')) items.push({ label: t('nav.logs'), icon: ScrollText, to: `${base}/logs`, active: active(`${base}/logs`) })
    sections.push({ label: org.value?.name ?? t('nav.organisation'), items })
    // Billing: Keston staff (in any organisation, with or without support
    // access) and its people who manage users or licences.
    if (me.value?.platformAdmin || can('users.view') || can('users.licences'))
      sections.push({
        label: t('nav.billing'),
        items: [{ label: t('nav.licences'), icon: CreditCard, to: `${base}/billing/licences`, active: active(`${base}/billing`, false) }],
      })
  }
  // Keston's own: service health and announcements, for every admin.
  sections.push({
    label: t('nav.keston'),
    items: [
      { label: t('nav.health'), icon: Activity, to: '/health', active: active('/health'), badge: activeIncidents.value.length || undefined, badgeColor: 'red' },
      {
        label: t('nav.messageCentre'),
        icon: Megaphone,
        to: '/message-centre',
        active: active('/message-centre'),
        badge: unreadMessages.value || undefined,
        badgeColor: 'primary',
      },
      // Personal accounts: Keston staff look after them.
      ...(me.value?.platformAdmin
        ? [{ label: t('nav.personalAccounts'), icon: UserRound, to: '/personal-accounts', active: active('/personal-accounts') }]
        : []),
      // On a phone: how to put it on the home screen.
      ...(offerInstall && !installed.value ? [{ label: t('install.useAsApp'), icon: Smartphone, onSelect: () => (installing.value = true) }] : []),
    ],
  })
  return sections
})

// The "Keston Admin" title goes to the current organisation's dashboard: the
// one in the URL, otherwise your own (also for Keston staff, who otherwise
// land on the list of organisations).
const homeTo = computed(() => {
  const id = orgId.value ?? me.value?.organisation.id
  return id ? `/organisations/${id}` : '/'
})

/** The organisation you're looking at, named at the top of the account menu. */
const currentName = computed(() => org.value?.name ?? me.value?.activeOrganisation.name ?? me.value?.organisation.name ?? '')

const user = computed(() =>
  me.value
    ? { name: me.value.user.name, email: me.value.user.email, organisation: currentName.value, avatar: me.value.user.avatar }
    : undefined,
)


function accountSettings() {
  // Your own account (password, MFA, profile) is in Keston ID.
  window.location.assign(`${window.location.protocol}//${window.location.hostname.replace(/^admin\./, 'id.')}/account`)
}
</script>

<template>
  <div v-if="error" class="flex min-h-dvh items-center justify-center bg-background p-4">
    <Card class="w-full max-w-100">
      <EmptyState
        v-if="offline"
        :icon="WifiOff"
        :title="t('layout.offline')"
        :heading-level="2"
        :ui="{ icon: 'mb-2 rounded-full bg-ink/5 p-4 [&>svg]:size-10', title: 'text-xl', description: 'text-balance' }"
      >
        <template #description><span role="alert">{{ error }}</span></template>
        <template #actions><Button variant="primary" @click="retry">{{ t('layout.tryAgain') }}</Button></template>
      </EmptyState>
      <div v-else class="flex flex-col gap-4">
        <div class="flex flex-col gap-2">
          <h1 class="text-xl font-bold">{{ t('layout.cantUse') }}</h1>
          <p class="text-sm" role="alert">{{ error }}</p>
        </div>
        <!-- Signed in as someone who isn't an admin: try another account. -->
        <div class="flex flex-wrap gap-2">
          <Button variant="primary" @click="switchUser()">{{ t('layout.switchUser') }}</Button>
          <Button @click="signOut()">{{ t('layout.signOut') }}</Button>
        </div>
      </div>
    </Card>
  </div>
  <div v-else-if="!me" class="flex min-h-dvh items-center justify-center bg-background"><Spinner :label="t('common.loading')" /></div>
  <AppShell
    v-else
    :title="t('layout.appName')"
    :title-to="homeTo"
    :header="{ logo: brandLogo }"
    :sections="nav"
    :user="user"
    :link-component="RouterLink"
    :footer="footer"
    :launcher="{ current: 'admin', apps: launcherApps ?? [ownApp], loginHint: me ? loginHintFor(me) : user?.email }"
    :user-actions="['account-settings', 'switch-account', 'log-out']"
    @account-settings="accountSettings"
    @switch-account="switchUser()"
    @log-out="signOut()"
  >
    <template #header-trailing>
      <NotificationPane :notifications="notifications" />
    </template>
    <!-- Using a Keston support account in another organisation. -->
    <Alert v-if="me.user.support" appearance="banner" :icon="LifeBuoy">
      <I18nT :keypath="me.user.expiresAt ? 'layout.supportAccountUntil' : 'layout.supportAccount'" tag="span" scope="global">
        <template #organisation><span class="font-bold">{{ me.organisation.name }}</span></template>
        <template v-if="me.user.expiresAt" #until>{{ formatDateTime(me.user.expiresAt) }}</template>
      </I18nT>
      <template #actions><Button size="sm" @click="switchUser()">{{ t('layout.switchAccount') }}</Button></template>
    </Alert>
    <!-- An incident is affecting a service. -->
    <Alert
      v-for="i in activeIncidents"
      :key="i.id"
      appearance="banner"
      :type="i.impact === 'outage' ? 'error' : 'warning'"
    >
      <span class="font-bold">{{ i.title }}</span>
      {{ t('health.affects', { services: i.services.map((s) => t(`health.services.${s}`)).join(', ') }) }}
      · {{ t(`health.incidentStatus.${i.status}`) }}
      <template #actions><Link :as="RouterLink" to="/health">{{ t('health.bannerLink') }}</Link></template>
    </Alert>
    <!-- A new page for each path; pages whose URL carries filters (Logs)
         watch the query themselves, so typing in a filter isn't lost. -->
    <RouterView :key="route.path" />
    <PromptsPopup
      v-model:show="showPrompts"
      :invitations="prompts.guestInvitations"
      :moves="prompts.moveRequests"
      @answered="answered"
    />
  </AppShell>
  <InstallApp v-if="offerInstall" v-model:open="installing" />
</template>
