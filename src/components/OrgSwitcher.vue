<script setup lang="ts">
import { Building2, Search } from '@lucide/vue'
import { ActionList, type ActionListItem, AsyncState, Badge, Button, type ButtonStatus, ConfirmDialog, Slideover, useNotifications } from '@thekestongroup/ui'
import { computed, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import { api, type MyOrganisation } from '../lib/api'
import { useI18n } from 'vue-i18n'

const { t } = useI18n()

/**
 * The organisation switcher, opened from the organisation's name in the
 * account menu: your own organisation (Home) and the ones you're a guest in
 * (Guest), and for TKG Admins "Browse all organisations" (the list with
 * search). You can leave an organisation you're a guest in here too.
 */
const props = defineProps<{
  /** The organisation open now. */
  currentId?: string
}>()
const open = defineModel<boolean>('open', { default: false })
const router = useRouter()
const { notify } = useNotifications()

const list = ref<MyOrganisation[]>([])
const canBrowseAll = ref(false)
const loading = ref(false)
const error = ref<string>()
const leaving = ref<MyOrganisation>()
const leaveStatus = ref<ButtonStatus>('idle')

async function load() {
  loading.value = true
  error.value = undefined
  try {
    const res = await api.myOrganisations()
    list.value = res.organisations
    canBrowseAll.value = res.canBrowseAll
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e)
  } finally {
    loading.value = false
  }
}
watch(open, (o) => {
  if (o) {
    leaving.value = undefined
    load()
  }
})

// One row per organisation (the key is where it goes), then "Browse all".
const BROWSE_ALL = '/organisations'
const pathOf = (o: MyOrganisation) => `/organisations/${o.id}`
const byPath = (path: string) => list.value.find((o) => pathOf(o) === path)
const items = computed<ActionListItem[]>(() => [
  ...list.value.map((o) => ({
    key: pathOf(o),
    label: o.name,
    description: o.canManage ? o.domain : t('switcher.noAccess'),
    icon: Building2,
    disabled: !o.canManage,
    current: o.id === props.currentId
  })),
  ...(canBrowseAll.value
    ? [{ key: BROWSE_ALL, label: t('switcher.browseAll'), description: t('switcher.browseAllDescription'), icon: Search }]
    : [])
])

function go(to: string) {
  open.value = false
  router.push(to)
}

async function leave() {
  const o = leaving.value
  if (!o?.guestId) return
  leaveStatus.value = 'loading'
  try {
    await api.leaveGuest(o.guestId)
    notify({ type: 'success', title: t('switcher.left', { name: o.name }) })
    const wasHere = props.currentId === o.id
    leaving.value = undefined
    await load()
    if (wasHere) go(`/organisations/${list.value[0]?.id ?? ''}`)
  } catch (e) {
    notify({ type: 'error', title: t('switcher.couldntLeave'), description: e instanceof Error ? e.message : String(e) })
  } finally {
    leaveStatus.value = 'idle'
  }
}
</script>

<template>
  <Slideover v-model:open="open" :title="t('switcher.title')" :description="t('switcher.description')">
    <template #body>
      <AsyncState :loading="loading && !list.length" :error="error" :error-title="t('switcher.couldntLoad')" :loading-label="t('common.loading')">
      <ActionList :label="t('switcher.title')" :items="items" @select="(item) => go(item.key!)">
        <template #badges="{ item }">
          <template v-if="item.key !== BROWSE_ALL">
            <Badge size="sm" :color="byPath(item.key!)?.home ? 'primary' : 'blue'">{{ byPath(item.key!)?.home ? t('switcher.home') : t('switcher.guest') }}</Badge>
            <Badge v-if="item.current" size="sm" color="green">{{ t('switcher.current') }}</Badge>
          </template>
        </template>
        <template #after="{ item }">
          <Button v-if="byPath(item.key!)?.guestId" size="sm" @click="leaving = byPath(item.key!)">{{ t('switcher.leave') }}</Button>
        </template>
      </ActionList>
      </AsyncState>
      <ConfirmDialog
        :open="!!leaving"
        :title="leaving ? t('switcher.leaveTitle', { name: leaving.name }) : ''"
        :description="leaving ? t('switcher.leaveDescription', { name: leaving.name }) : ''"
        :confirm-label="t('switcher.leaveConfirm')"
        danger
        :status="leaveStatus"
        @update:open="(o: boolean) => !o && (leaving = undefined)"
        @confirm="leave"
      />
    </template>
  </Slideover>
</template>
