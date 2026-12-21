<script setup lang="ts">
import { Copy, KeyRound, ShieldOff, TriangleAlert, UserRound, UserRoundCheck, UserRoundX } from '@lucide/vue'
import {
  Avatar,
  Badge,
  Button,
  type ButtonStatus,
  Card,
  ConfirmDialog,
  EmptyState,
  Input,
  PageHeader,
  PageSection,
  Slideover,
  SummaryList,
  Table,
  type TableColumn,
  RelativeTime,
  formatDate,
  useNotifications,
} from '@thekestongroup/ui'
import { computed, onMounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import PlanCard from '../components/PlanCard.vue'
import { api, type User, type UserActivity } from '../lib/api'

/**
 * Personal accounts (Keston staff): people who signed up themselves, with
 * no organisation to look after them. Staff can find an account and get
 * someone back in (a new password, MFA turned off) or disable and enable
 * it. Nothing else: personal accounts have no settings or policies here.
 */
const { t } = useI18n()
const { notify } = useNotifications()

const orgId = ref<string>()
const users = ref<User[]>([])
const loading = ref(true)
const loadError = ref<string>()
const search = ref('')
// Last sign-in and regularly active (signed in on 8+ of the last 30 days), by user ID.
const activity = ref<Record<string, UserActivity>>({})

const message = (e: unknown) => (e instanceof Error ? e.message : String(e))

async function load() {
  if (!orgId.value) return
  loading.value = true
  try {
    const [list, act] = await Promise.all([
      api.users(orgId.value, search.value.trim() ? { q: search.value.trim() } : {}),
      api.userActivity(orgId.value).catch(() => undefined),
    ])
    users.value = list
    if (act) activity.value = act.users
    loadError.value = undefined
  } catch (e) {
    loadError.value = message(e)
  } finally {
    loading.value = false
  }
}

onMounted(async () => {
  try {
    orgId.value = (await api.personalOrganisation()).id
    await load()
  } catch (e) {
    loadError.value = message(e)
    loading.value = false
  }
})

// Search as they type, a moment after they stop.
let timer: ReturnType<typeof setTimeout> | undefined
watch(search, () => {
  clearTimeout(timer)
  timer = setTimeout(load, 300)
})

const columns = computed<TableColumn<User>[]>(() => [
  { key: 'name', label: t('personalAccounts.columns.name'), rowHeader: true },
  { key: 'email', label: t('personalAccounts.columns.email') },
  { key: 'status', label: t('personalAccounts.columns.status') },
  { key: 'mfa', label: t('personalAccounts.columns.mfa') },
  { key: 'lastSignIn', label: t('personalAccounts.columns.lastSignIn'), nowrap: true },
  { key: 'regularlyActive', label: t('personalAccounts.columns.regularlyActive') },
  { key: 'createdAt', label: t('personalAccounts.columns.created'), nowrap: true },
])
const appName = (a: UserActivity) => a.lastSignInApp || t('personalAccounts.kestonId')

// ── One account ─────────────────────────────────────────────────────────────

// The account in the URL (?account=id), so a row opens it and the link can be shared.
const route = useRoute()
const router = useRouter()
const selected = ref<User>()
const accountLink = (row: User) => ({ path: '/personal-accounts', query: { account: row.id } })
watch(
  [() => route.query.account, orgId],
  async ([id]) => {
    if (typeof id !== 'string' || !orgId.value) return void (selected.value = undefined)
    if (selected.value?.id === id) return
    selected.value = users.value.find((u) => u.id === id) ?? (await api.user(orgId.value, id).catch(() => undefined))
  },
  { immediate: true },
)
const open = computed({
  get: () => !!selected.value,
  set: (v) => {
    if (!v) router.replace({ path: '/personal-accounts' })
  },
})
const details = computed(() => {
  const u = selected.value
  if (!u) return []
  return [
    { label: t('personalAccounts.columns.email'), value: u.email },
    { label: t('personalAccounts.columns.status'), value: u.status === 'active' ? t('personalAccounts.active') : t('personalAccounts.disabled') },
    { label: t('personalAccounts.columns.mfa'), value: u.mfa ? t('personalAccounts.mfaOn') : t('personalAccounts.mfaOff') },
    { label: t('personalAccounts.columns.created'), value: formatDate(u.createdAt) },
    {
      label: t('personalAccounts.columns.lastSignIn'),
      value: activity.value[u.id]?.lastSignInAt
        ? t('personalAccounts.lastSignInApp', { date: new Date(activity.value[u.id]!.lastSignInAt!).toLocaleString('en-GB', { dateStyle: 'medium', timeStyle: 'short' }), app: appName(activity.value[u.id]!) })
        : t('personalAccounts.never'),
    },
    {
      label: t('personalAccounts.columns.regularlyActive'),
      value: activity.value[u.id]?.regularlyActive ? t('personalAccounts.regularlyActiveYes') : t('personalAccounts.regularlyActiveNo'),
      description: t('personalAccounts.activeDays', { n: activity.value[u.id]?.activeDays ?? 0 }, activity.value[u.id]?.activeDays ?? 0),
    },
    { label: t('personalAccounts.accountId'), value: u.id },
  ]
})

async function refresh(id: string) {
  const fresh = await api.user(orgId.value!, id)
  users.value = users.value.map((u) => (u.id === id ? { ...u, ...fresh } : u))
  if (selected.value?.id === id) selected.value = { ...selected.value, ...fresh }
}

// Reset password: Keston ID makes one up, shown once; they choose their own
// when they next sign in.
const confirmReset = ref(false)
const resetStatus = ref<ButtonStatus>('idle')
const newPassword = ref<string>()
async function resetPassword() {
  const u = selected.value!
  resetStatus.value = 'loading'
  try {
    const done = await api.resetPassword(orgId.value!, u.id, { generatePassword: true, requirePasswordChange: true })
    newPassword.value = done?.password
    confirmReset.value = false
    await refresh(u.id)
  } catch (e) {
    notify({ type: 'error', title: t('personalAccounts.couldntReset'), description: message(e) })
  } finally {
    resetStatus.value = 'idle'
  }
}
async function copyPassword() {
  try {
    await navigator.clipboard.writeText(newPassword.value ?? '')
    notify({ type: 'success', title: t('addUser.passwordCopied') })
  } catch {
    notify({ type: 'error', title: t('addUser.couldntCopy'), description: t('addUser.couldntCopyDescription') })
  }
}
watch(selected, (now, before) => {
  if (now?.id !== before?.id) newPassword.value = undefined
})

// Turn off MFA: their authenticator app and every passkey go.
const confirmMfaOff = ref(false)
const mfaStatus = ref<ButtonStatus>('idle')
async function turnOffMfa() {
  const u = selected.value!
  mfaStatus.value = 'loading'
  try {
    await api.disableMfa(orgId.value!, u.id)
    confirmMfaOff.value = false
    await refresh(u.id)
    notify({ type: 'success', title: t('userDetail.mfaOff'), description: t('userDetail.mfaOffDescription', { name: u.name }) })
  } catch (e) {
    notify({ type: 'error', title: t('userDetail.couldntTurnOffMfa'), description: message(e) })
  } finally {
    mfaStatus.value = 'idle'
  }
}

// Disable (confirmed) and enable.
const confirmDisable = ref(false)
const statusStatus = ref<ButtonStatus>('idle')
async function setStatus(status: User['status']) {
  const u = selected.value!
  statusStatus.value = 'loading'
  try {
    await api.setStatus(orgId.value!, u.id, status)
    confirmDisable.value = false
    await refresh(u.id)
    notify({
      type: 'success',
      title: status === 'disabled' ? t('userDetail.disabled') : t('userDetail.enabled'),
      description: status === 'disabled' ? t('users.signInBlockedDescription', { name: u.name }) : t('users.signInUnblockedDescription', { name: u.name }),
    })
  } catch (e) {
    notify({ type: 'error', title: t('users.couldntChange'), description: message(e) })
  } finally {
    statusStatus.value = 'idle'
  }
}
</script>

<template>
  <div>
    <PageSection padding="sm" width="full" as="div">
      <PageHeader :title="t('nav.personalAccounts')" :description="t('personalAccounts.description')" />
    </PageSection>

    <PageSection padding="sm" width="full" as="div">
      <Input v-model="search" type="search" :label="t('personalAccounts.search')" :placeholder="t('personalAccounts.searchPlaceholder')" class="max-w-120" />
    </PageSection>

    <PageSection v-if="loadError" padding="sm" width="full" as="div">
      <Card>
        <EmptyState :icon="TriangleAlert" :title="t('personalAccounts.couldntLoad')" :description="loadError" />
      </Card>
    </PageSection>
    <PageSection v-else padding="sm" width="full" as="div">
      <Card padding="none">
        <Table
          :columns="columns"
          :rows="users"
          row-key="id"
          :loading="loading"
          :caption="t('nav.personalAccounts')"
          :row-link="accountLink"
          :link-component="RouterLink"
        >
          <template #cell-name="{ row }">
            <span class="flex items-center gap-2">
              <Avatar :user="row" size="sm" decorative />
              {{ row.name }}
            </span>
          </template>
          <template #cell-status="{ row }">
            <Badge :color="row.status === 'active' ? 'green' : 'red'">
              {{ row.status === 'active' ? t('personalAccounts.active') : t('personalAccounts.disabled') }}
            </Badge>
          </template>
          <template #cell-mfa="{ row }">{{ row.mfa ? t('personalAccounts.mfaOn') : t('personalAccounts.mfaOff') }}</template>
          <template #cell-lastSignIn="{ row }">
            <RelativeTime v-if="activity[row.id]?.lastSignInAt" :date="activity[row.id]!.lastSignInAt!" />
            <span v-else class="text-ink/65">{{ t('personalAccounts.never') }}</span>
          </template>
          <template #cell-regularlyActive="{ row }">
            <Badge v-if="activity[row.id]?.regularlyActive" color="green">{{ t('personalAccounts.regularlyActiveYes') }}</Badge>
            <span v-else class="text-ink/65">{{ t('personalAccounts.regularlyActiveNo') }}</span>
          </template>
          <template #cell-createdAt="{ row }">{{ formatDate(row.createdAt) }}</template>
          <template #empty>
            <EmptyState
              size="sm"
              :icon="UserRound"
              :title="search ? t('personalAccounts.noMatches') : t('personalAccounts.none')"
              :description="search ? t('personalAccounts.noMatchesDescription') : t('personalAccounts.noneDescription')"
              class="p-0"
            />
          </template>
        </Table>
      </Card>
    </PageSection>

    <Slideover v-model:open="open" :title="selected?.name ?? ''" :description="t('personalAccounts.panelDescription')">
      <template #body>
        <div v-if="selected" class="flex flex-col gap-6">
          <SummaryList :items="details" />

          <PlanCard v-if="orgId" :org-id="orgId" :user-id="selected.id" />

          <div v-if="newPassword" class="flex flex-col gap-3">
            <SummaryList :items="[{ label: t('personalAccounts.newPassword'), value: newPassword }]" layout="stacked">
              <template #value="{ item }"><span class="font-mono select-all">{{ item.value }}</span></template>
            </SummaryList>
            <p class="text-sm text-ink/65">{{ t('personalAccounts.newPasswordHelp') }}</p>
            <div>
              <Button @click="copyPassword">
                <template #leading><Copy /></template>
                {{ t('addUser.copyPassword') }}
              </Button>
            </div>
          </div>

          <div class="flex flex-col gap-2">
            <h3 class="text-sm font-bold">{{ t('personalAccounts.getBackIn') }}</h3>
            <div class="flex flex-wrap gap-2">
              <Button @click="confirmReset = true">
                <template #leading><KeyRound /></template>
                {{ t('users.resetPassword') }}
              </Button>
              <Button v-if="selected.mfa || selected.passkeys > 0" @click="confirmMfaOff = true">
                <template #leading><ShieldOff /></template>
                {{ t('userDetail.turnOffMfa') }}
              </Button>
            </div>
          </div>

          <div class="flex flex-col gap-2">
            <h3 class="text-sm font-bold">{{ t('personalAccounts.access') }}</h3>
            <div>
              <Button v-if="selected.status === 'active'" @click="confirmDisable = true">
                <template #leading><UserRoundX /></template>
                {{ t('personalAccounts.disable') }}
              </Button>
              <Button v-else :status="statusStatus" :loading-text="t('personalAccounts.enabling')" @click="setStatus('active')">
                <template #leading><UserRoundCheck /></template>
                {{ t('personalAccounts.enable') }}
              </Button>
            </div>
          </div>
        </div>
      </template>
    </Slideover>

    <ConfirmDialog
      v-model:open="confirmReset"
      :title="t('personalAccounts.resetTitle', { name: selected?.name ?? '' })"
      :description="t('personalAccounts.resetDescription')"
      :confirm-label="t('users.resetPassword')"
      :status="resetStatus"
      :loading-text="t('bulk.resetPassword.loading')"
      @confirm="resetPassword"
    />
    <ConfirmDialog
      v-model:open="confirmMfaOff"
      :title="t('userDetail.turnOffNamed', { name: selected?.name ?? '' })"
      :description="t('userDetail.turnOffDescription')"
      :confirm-label="t('userDetail.turnOffMfa')"
      danger
      :status="mfaStatus"
      :loading-text="t('userDetail.turningOff')"
      @confirm="turnOffMfa"
    />
    <ConfirmDialog
      v-model:open="confirmDisable"
      :title="t('personalAccounts.disableTitle', { name: selected?.name ?? '' })"
      :description="t('personalAccounts.disableDescription')"
      :confirm-label="t('personalAccounts.disable')"
      danger
      :status="statusStatus"
      :loading-text="t('personalAccounts.disabling')"
      @confirm="setStatus('disabled')"
    />
  </div>
</template>
