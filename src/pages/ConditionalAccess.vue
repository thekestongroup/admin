<script setup lang="ts">
import { ArrowDown, ArrowUp, Lock, Pencil, Plus, ToggleLeft, ToggleRight, Trash2, TriangleAlert } from '@lucide/vue'
import {
  Badge,
  Button,
  type ButtonStatus,
  Card,
  Chip,
  ConfirmDialog,
  EmptyState,
  Input,
  Menu,
  type MenuItem,
  moveItem,
  PageHeader,
  PageSection,
  RadioGroup,
  Select,
  Slideover,
  Spinner,
  Table,
  type TableColumn,
  useNotifications,
} from '@thekestongroup/ui'
import { computed, onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute } from 'vue-router'
import {
  ApiError,
  api,
  type ConditionalAccessAction,
  type ConditionalAccessPolicy,
  type MfaRuleOptions,
} from '../lib/api'
import { useUnsaved } from '../lib/unsaved'

const { t } = useI18n()
const route = useRoute()
const orgId = route.params.orgId as string
const { notify } = useNotifications()
const message = (e: unknown) => (e instanceof Error ? e.message : String(e))

const policies = ref<ConditionalAccessPolicy[]>()
const options = ref<MfaRuleOptions>()
const error = ref<string>()

async function load() {
  try {
    ;[policies.value, options.value] = await Promise.all([
      api.conditionalAccessPolicies(orgId),
      api.conditionalAccessOptions(orgId),
    ])
    error.value = undefined
  } catch (e) {
    error.value = message(e)
  }
}
onMounted(load)

const nameOf = (list: { id: string; name: string }[], id: string) => list.find((x) => x.id === id)?.name ?? t('mfa.rules.unknown')
function appliesTo(p: ConditionalAccessPolicy): string {
  const opt = options.value
  const parts = [
    opt && p.users.length ? t('mfa.rules.users', { names: p.users.map((id) => nameOf(opt.users, id)).join(', ') }) : '',
    opt && p.groups.length ? t('mfa.rules.groups', { names: p.groups.map((id) => nameOf(opt.groups, id)).join(', ') }) : '',
    opt && p.apps.length ? t('mfa.rules.apps', { names: p.apps.map((id) => nameOf(opt.apps, id)).join(', ') }) : '',
    p.ipRanges.length ? t('mfa.rules.ipAddresses', { names: p.ipRanges.join(', ') }) : '',
    p.excludeIpRanges.length ? t('conditionalAccess.excludingIps', { names: p.excludeIpRanges.join(', ') }) : '',
    p.maxSessionMinutes ? t('conditionalAccess.sessionLimit', { minutes: p.maxSessionMinutes }) : '',
  ].filter(Boolean)
  return parts.length ? parts.join(' · ') : t('mfa.rules.everyone')
}

const columns = computed<TableColumn<ConditionalAccessPolicy>[]>(() => [
  { key: 'name', label: t('conditionalAccess.columns.policy'), rowHeader: true },
  { key: 'applies', label: t('mfa.rules.columns.appliesTo'), nowrap: false },
  { key: 'action', label: t('conditionalAccess.columns.action') },
  { key: 'actions', label: t('common.actions'), hideLabel: true, align: 'end' },
])

function menu(p: ConditionalAccessPolicy, i: number, moveTo: (to: number) => void): MenuItem[] {
  const last = (policies.value?.length ?? 0) - 1
  return [
    { label: t('common.change'), icon: Pencil, onSelect: () => openEditor(p) },
    { label: t('mfa.rules.moveUp'), icon: ArrowUp, disabled: i === 0, onSelect: () => moveTo(i - 1) },
    { label: t('mfa.rules.moveDown'), icon: ArrowDown, disabled: i === last, onSelect: () => moveTo(i + 1) },
    p.enabled
      ? { label: t('mfa.rules.disable'), icon: ToggleLeft, onSelect: () => toggle(p) }
      : { label: t('mfa.rules.enable'), icon: ToggleRight, onSelect: () => toggle(p) },
    { label: t('common.delete'), icon: Trash2, onSelect: () => (deleting.value = p) },
  ]
}

async function toggle(p: ConditionalAccessPolicy) {
  try {
    await api.saveConditionalAccessPolicy(orgId, { ...p, enabled: !p.enabled })
    await load()
  } catch (e) {
    notify({ type: 'error', title: t('conditionalAccess.couldntSave'), description: message(e) })
  }
}

async function reorder(from: number, to: number) {
  const before = policies.value!
  const moved = moveItem(before, from, to)
  policies.value = moved
  try {
    policies.value = await api.orderConditionalAccessPolicies(
      orgId,
      moved.map((p) => p.id),
    )
  } catch (e) {
    policies.value = before
    notify({ type: 'error', title: t('conditionalAccess.couldntSave'), description: message(e) })
  }
}

// ── Editor ───────────────────────────────────────────────────────────────────
const editing = ref(false)
const current = ref<ConditionalAccessPolicy>()
const blank = () => ({
  name: '',
  enabled: true,
  action: 'require_mfa' as ConditionalAccessAction,
  users: [] as string[],
  groups: [] as string[],
  apps: [] as string[],
  ipRanges: [] as string[],
  excludeIpRanges: [] as string[],
  maxSessionStr: '',
})
const form = reactive(blank())
const errors = reactive<Record<string, string | undefined>>({})
const status = ref<ButtonStatus>('idle')
const newRange = ref('')
const newExcludeRange = ref('')

function openEditor(p?: ConditionalAccessPolicy) {
  current.value = p
  Object.assign(
    form,
    blank(),
    p
      ? {
          ...p,
          users: [...p.users],
          groups: [...p.groups],
          apps: [...p.apps],
          ipRanges: [...p.ipRanges],
          excludeIpRanges: [...p.excludeIpRanges],
          maxSessionStr: p.maxSessionMinutes ? String(p.maxSessionMinutes) : '',
        }
      : {},
  )
  for (const k of Object.keys(errors)) errors[k] = undefined
  newRange.value = ''
  newExcludeRange.value = ''
  status.value = 'idle'
  editing.value = true
}

const userOptions = computed(() => (options.value?.users ?? []).map((u) => ({ label: u.name, value: u.id, description: u.extra })))
const groupOptions = computed(() => (options.value?.groups ?? []).map((g) => ({ label: g.name, value: g.id })))
const appOptions = computed(() => (options.value?.apps ?? []).map((a) => ({ label: a.name, value: a.id, description: a.extra })))
const actionOptions = computed(() => [
  { label: t('conditionalAccess.actions.allow'), value: 'allow' },
  { label: t('conditionalAccess.actions.require_mfa'), value: 'require_mfa' },
  { label: t('conditionalAccess.actions.require_passkey'), value: 'require_passkey' },
  { label: t('conditionalAccess.actions.block'), value: 'block' },
])

function addIp(target: 'ipRanges' | 'excludeIpRanges') {
  const draft = target === 'ipRanges' ? newRange : newExcludeRange
  const v = draft.value.trim()
  errors[target] = undefined
  if (!v) return
  if (form[target].includes(v)) {
    errors[target] = t('mfa.rule.alreadyListed', { value: v })
    return
  }
  form[target] = [...form[target], v]
  draft.value = ''
}

async function save() {
  for (const k of Object.keys(errors)) errors[k] = undefined
  if (newRange.value.trim()) addIp('ipRanges')
  if (newExcludeRange.value.trim()) addIp('excludeIpRanges')
  if (!form.name.trim()) errors.name = t('conditionalAccess.nameRequired')
  let maxSessionMinutes: number | undefined
  if (form.maxSessionStr.trim()) {
    const n = Number(form.maxSessionStr.trim())
    if (!Number.isInteger(n) || n < 1 || n > 43200) errors.maxSessionMinutes = t('conditionalAccess.invalidSession')
    else maxSessionMinutes = n
  }
  if (errors.name || errors.ipRanges || errors.excludeIpRanges || errors.maxSessionMinutes) return
  status.value = 'loading'
  try {
    await api.saveConditionalAccessPolicy(orgId, {
      id: current.value?.id,
      name: form.name.trim(),
      enabled: form.enabled,
      action: form.action,
      users: form.users,
      groups: form.groups,
      apps: form.apps,
      ipRanges: form.ipRanges,
      excludeIpRanges: form.excludeIpRanges,
      maxSessionMinutes,
    })
    editing.value = false
    await load()
  } catch (e) {
    status.value = 'idle'
    if (e instanceof ApiError && e.field) errors[e.field] = e.message
    else notify({ type: 'error', title: t('conditionalAccess.couldntSave'), description: message(e) })
  }
}

const deleting = ref<ConditionalAccessPolicy>()
const deleteStatus = ref<ButtonStatus>('idle')
async function remove() {
  if (!deleting.value) return
  deleteStatus.value = 'loading'
  try {
    await api.deleteConditionalAccessPolicy(orgId, deleting.value.id)
    deleting.value = undefined
    await load()
  } catch (e) {
    notify({ type: 'error', title: t('conditionalAccess.couldntDelete'), description: message(e) })
  } finally {
    deleteStatus.value = 'idle'
  }
}

const actionColor = (a: ConditionalAccessAction) => (a === 'block' ? 'red' : a === 'allow' ? 'green' : 'blue')
const unsaved = useUnsaved(editing, () => [form, newRange.value, newExcludeRange.value])
</script>

<template>
  <div>
    <PageSection padding="sm" width="narrow" as="div">
      <PageHeader
        :title="t('conditionalAccess.title')"
        :description="t('conditionalAccess.description')"
        :breadcrumb="[{ label: t('nav.security'), icon: Lock }, { label: t('conditionalAccess.title') }]"
      >
        <template #actions>
          <Button variant="primary" @click="openEditor()">
            <template #leading><Plus /></template>
            {{ t('conditionalAccess.addPolicy') }}
          </Button>
        </template>
      </PageHeader>
    </PageSection>

    <PageSection v-if="error" padding="sm" width="narrow" as="div">
      <Card>
        <EmptyState :icon="TriangleAlert" :title="t('conditionalAccess.couldntLoad')" :description="error" />
      </Card>
    </PageSection>
    <PageSection v-else-if="!policies || !options" padding="sm" width="narrow" as="div">
      <div class="flex justify-center py-12"><Spinner :label="t('common.loading')" /></div>
    </PageSection>
    <PageSection v-else padding="sm" width="narrow" as="div">
      <Card :title="t('conditionalAccess.policiesTitle')" :description="t('conditionalAccess.policiesDescription')">
        <EmptyState
          v-if="!policies.length"
          size="sm"
          :icon="Lock"
          :title="t('conditionalAccess.emptyTitle')"
          :description="t('conditionalAccess.emptyDescription')"
          class="p-0"
        />
        <Table v-else :columns="columns" :rows="policies" row-key="id" reorderable @reorder="reorder">
          <template #cell-name="{ row }">
            <span :class="!row.enabled && 'text-ink/55 line-through'">{{ row.name }}</span>
          </template>
          <template #cell-applies="{ row }">
            <span class="text-xs text-ink/65">{{ appliesTo(row) }}</span>
          </template>
          <template #cell-action="{ row }">
            <Badge :color="actionColor(row.action)" size="sm">{{ t(`conditionalAccess.actions.${row.action}`) }}</Badge>
          </template>
          <template #cell-actions="{ row, index }">
            <Menu :items="menu(row, index, (to) => reorder(index, to))" :label="t('common.actions')" size="sm" />
          </template>
        </Table>
      </Card>
    </PageSection>

    <Slideover
      v-model:open="editing"
      :unsaved-changes="unsaved"
      :title="current ? t('conditionalAccess.editTitle') : t('conditionalAccess.addPolicy')"
      initial-focus="auto"
    >
      <template #body>
        <form class="flex flex-col gap-4" novalidate @submit.prevent="save">
          <Input v-model="form.name" :label="t('common.name')" autocomplete="off" :error-text="errors.name" />
          <RadioGroup v-model="form.action" :label="t('conditionalAccess.columns.action')" :options="actionOptions" />
          <Select v-model="form.users" :label="t('mfa.rule.users')" :placeholder="t('mfa.rule.anyone')" :options="userOptions" :error-text="errors.users" multiple searchable />
          <Select v-model="form.groups" :label="t('mfa.rule.groups')" :placeholder="t('mfa.rule.anyGroup')" :options="groupOptions" :error-text="errors.groups" multiple searchable />
          <Select v-model="form.apps" :label="t('mfa.rule.apps')" :placeholder="t('mfa.rule.anyApp')" :options="appOptions" :error-text="errors.apps" multiple searchable />
          <div class="flex flex-col gap-2">
            <div class="flex items-start gap-2">
              <Input v-model="newRange" :label="t('mfa.rule.ipAddresses')" :error-text="errors.ipRanges" class="flex-1" @keydown.enter.prevent="addIp('ipRanges')" />
              <Button class="mt-6.5 shrink-0" @click="addIp('ipRanges')">{{ t('common.add') }}</Button>
            </div>
            <ul v-if="form.ipRanges.length" class="flex flex-wrap gap-2">
              <li v-for="r in form.ipRanges" :key="r">
                <Chip removable :remove-label="t('common.removeItem', { name: r })" @remove="form.ipRanges = form.ipRanges.filter((x) => x !== r)">{{ r }}</Chip>
              </li>
            </ul>
          </div>
          <div class="flex flex-col gap-2">
            <div class="flex items-start gap-2">
              <Input v-model="newExcludeRange" :label="t('conditionalAccess.excludeIpsLabel')" :error-text="errors.excludeIpRanges" class="flex-1" @keydown.enter.prevent="addIp('excludeIpRanges')" />
              <Button class="mt-6.5 shrink-0" @click="addIp('excludeIpRanges')">{{ t('common.add') }}</Button>
            </div>
            <ul v-if="form.excludeIpRanges.length" class="flex flex-wrap gap-2">
              <li v-for="r in form.excludeIpRanges" :key="r">
                <Chip removable :remove-label="t('common.removeItem', { name: r })" @remove="form.excludeIpRanges = form.excludeIpRanges.filter((x) => x !== r)">{{ r }}</Chip>
              </li>
            </ul>
          </div>
          <Input
            v-model="form.maxSessionStr"
            :label="t('conditionalAccess.maxSessionLabel')"
            :helper="t('conditionalAccess.maxSessionHelper')"
            type="number"
            :error-text="errors.maxSessionMinutes"
          />
          <button type="submit" class="hidden" tabindex="-1" aria-hidden="true" />
        </form>
      </template>
      <template #footer="{ close }">
        <Button :disabled="status !== 'idle'" @click="close">{{ t('common.cancel') }}</Button>
        <Button variant="primary" :status="status" :loading-text="t('common.saving')" @click="save">{{ t('common.save') }}</Button>
      </template>
    </Slideover>

    <ConfirmDialog
      :open="!!deleting"
      :title="deleting ? t('conditionalAccess.deleteTitle', { name: deleting.name }) : ''"
      :description="t('conditionalAccess.deleteDescription')"
      :confirm-label="t('common.delete')"
      danger
      :status="deleteStatus"
      :loading-text="t('common.deleting')"
      @update:open="(v) => !v && (deleting = undefined)"
      @confirm="remove"
    />
  </div>
</template>
