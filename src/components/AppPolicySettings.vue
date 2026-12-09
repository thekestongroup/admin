<script setup lang="ts">
import { ArrowDown, ArrowUp, Pencil, Plus, ToggleLeft, ToggleRight, Trash2 } from '@lucide/vue'
import {
  Badge,
  Button,
  type ButtonStatus,
  Card,
  ConfirmDialog,
  EmptyState,
  Menu,
  type MenuItem,
  moveItem,
  Select,
  type SelectProps,
  SettingsRow,
  Switch,
  Table,
  type TableColumn,
  useNotifications,
} from '@thekestongroup/ui'
import { computed, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import AppSettingRuleSlideover from './AppSettingRuleSlideover.vue'
import {
  api,
  type AppChoiceDecl,
  type AppPolicyDecl,
  type AppPolicyModeName,
  type AppRuleOptions,
  type AppSettingRule,
  type AppSettingsState,
} from '../lib/api'
import { localText } from '../lib/appSettings'

const { t } = useI18n()

/**
 * One of an app's policies, on its own page (like MFA settings): who can
 * (No one, Everyone, or Custom policies: rules in order, the first that
 * matches decides, then Everyone else), and the choices that go with it.
 * The app declares it all; changes save straight away.
 */
const props = defineProps<{
  orgId: string
  appId: string
  policy: AppPolicyDecl
  /** The page's settings: this policy's part is changed in place. */
  settings: AppSettingsState
  options: AppRuleOptions
}>()
const { notify } = useNotifications()
const message = (e: unknown) => (e instanceof Error ? e.message : String(e))

const state = computed(() => props.settings.policies[props.policy.key]!)
const defaultMode = computed<AppPolicyModeName>(() => (props.policy.default ? 'everyone' : 'nobody'))
const mode = computed(() => state.value.mode || defaultMode.value)

/** The app's default, marked: "No one (Default)". */
const marked = (label: string, isDefault: boolean) => (isDefault ? t('appSettings.default', { label }) : label)
const modeOptions = computed(() =>
  (['nobody', 'everyone', 'custom'] as const).map((m) => ({ value: m, label: marked(t(`appSettings.modes.${m}`), m === defaultMode.value) })),
)
const choiceOptions = (c: AppChoiceDecl) => c.options.map((o) => ({ value: o.value, label: marked(localText(o.label), o.value === c.default) }))

// ── Saving, with the status on the control ───────────────────────────────────
type Status = { status?: SelectProps['status']; text?: string }
const statuses = reactive<Record<string, Status>>({})
async function saving(key: string, run: () => Promise<void>) {
  statuses[key] = { status: 'loading', text: t('settings.saving') }
  try {
    await run()
    statuses[key] = { status: 'success', text: t('common.saved') }
    setTimeout(() => {
      if (statuses[key]?.status === 'success') statuses[key] = {}
    }, 2000)
  } catch (e) {
    statuses[key] = { status: 'error', text: t('settings.couldntSave') }
    notify({ type: 'error', title: t('appSettings.couldntSave'), description: message(e) })
  }
}

function setMode(value: AppPolicyModeName, everyoneElse = state.value.everyoneElse) {
  return saving(`mode:${props.policy.key}`, async () => {
    await api.setAppPolicyMode(props.orgId, props.appId, props.policy.key, value, everyoneElse)
    state.value.mode = value
    state.value.everyoneElse = everyoneElse
  })
}
function setEveryoneElse(on: boolean) {
  return saving(`else:${props.policy.key}`, async () => {
    await api.setAppPolicyMode(props.orgId, props.appId, props.policy.key, 'custom', on)
    state.value.everyoneElse = on
  })
}
function setChoice(c: AppChoiceDecl, value: string) {
  return saving(`choice:${c.key}`, async () => {
    await api.setAppChoice(props.orgId, props.appId, c.key, value)
    props.settings.choices[c.key] = value
  })
}

// ── Rules ────────────────────────────────────────────────────────────────────
const nameOf = (list: { id: string; name: string }[], id: string) => list.find((x) => x.id === id)?.name ?? t('apps.rules.unknown')
function appliesTo(r: AppSettingRule): string {
  const parts = [
    r.users.length ? t('apps.rules.users', { names: r.users.map((id) => nameOf(props.options.users, id)).join(', ') }) : '',
    r.groups.length ? t('apps.rules.groups', { names: r.groups.map((id) => nameOf(props.options.groups, id)).join(', ') }) : '',
    r.ipRanges.length ? t('apps.rules.ipAddresses', { names: r.ipRanges.join(', ') }) : '',
  ].filter(Boolean)
  return parts.length ? parts.join(' · ') : t('apps.rules.everyone')
}

const columns = computed<TableColumn<AppSettingRule>[]>(() => [
  { key: 'name', label: t('appSettings.columns.rule'), rowHeader: true },
  { key: 'applies', label: t('appSettings.columns.appliesTo'), nowrap: false },
  { key: 'answer', label: t('appSettings.columns.then') },
  { key: 'actions', label: t('common.actions'), hideLabel: true, align: 'end' },
])

function menu(r: AppSettingRule, i: number, moveTo: (to: number) => void): MenuItem[] {
  const last = state.value.rules.length - 1
  return [
    { label: t('common.change'), icon: Pencil, onSelect: () => edit(r) },
    { label: t('apps.rules.moveUp'), icon: ArrowUp, disabled: i === 0, onSelect: () => moveTo(i - 1) },
    { label: t('apps.rules.moveDown'), icon: ArrowDown, disabled: i === last, onSelect: () => moveTo(i + 1) },
    r.enabled
      ? { label: t('apps.rules.disable'), icon: ToggleLeft, onSelect: () => toggle(r) }
      : { label: t('apps.rules.enable'), icon: ToggleRight, onSelect: () => toggle(r) },
    { label: t('common.delete'), icon: Trash2, onSelect: () => (deleting.value = r) },
  ]
}

async function reload() {
  try {
    const fresh = await api.appSettings(props.orgId, props.appId)
    const p = fresh.policies[props.policy.key]
    if (p) state.value.rules = p.rules
  } catch (e) {
    notify({ type: 'error', title: t('apps.rules.couldntLoad'), description: message(e) })
  }
}

const editing = ref(false)
const current = ref<AppSettingRule>()
function edit(r?: AppSettingRule) {
  current.value = r
  editing.value = true
}

async function toggle(r: AppSettingRule) {
  try {
    await api.saveAppSettingRule(props.orgId, props.appId, props.policy.key, { ...r, enabled: !r.enabled })
    await reload()
    notify({ type: 'success', title: r.enabled ? t('apps.rules.disabled', { name: r.name }) : t('apps.rules.enabled', { name: r.name }) })
  } catch (e) {
    notify({ type: 'error', title: t('apps.rules.couldntChange'), description: message(e) })
  }
}

/** Dragged, or Move up / Move down: shown straight away, then saved. */
async function reorder(from: number, to: number) {
  const before = state.value.rules
  state.value.rules = moveItem(before, from, to)
  try {
    state.value.rules = await api.orderAppSettingRules(
      props.orgId,
      props.appId,
      props.policy.key,
      state.value.rules.map((r) => r.id),
    )
  } catch (e) {
    state.value.rules = before
    notify({ type: 'error', title: t('apps.rules.couldntMove'), description: message(e) })
  }
}

const deleting = ref<AppSettingRule>()
const deleteOpen = computed({
  get: () => !!deleting.value,
  set: (v) => {
    if (!v) deleting.value = undefined
  },
})
const deleteStatus = ref<ButtonStatus>('idle')
async function remove() {
  const r = deleting.value!
  deleteStatus.value = 'loading'
  try {
    await api.deleteAppSettingRule(props.orgId, props.appId, props.policy.key, r.id)
    deleting.value = undefined
    await reload()
    notify({ type: 'success', title: t('apps.rules.deleted'), description: t('apps.rules.deletedDescription', { name: r.name }) })
  } catch (e) {
    notify({ type: 'error', title: t('apps.rules.couldntDelete'), description: message(e) })
  } finally {
    deleteStatus.value = 'idle'
  }
}

const question = computed(() => localText(props.policy.question))
</script>

<template>
  <section class="flex flex-col gap-4" :aria-labelledby="`policy-${policy.key}`">
    <!-- Who: No one / Everyone / Custom policies, then the choices that go with it. -->
    <Card as="div">
      <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between sm:gap-6">
        <div class="flex min-w-0 flex-col gap-1">
          <h2 :id="`policy-${policy.key}`" class="text-base font-bold">{{ question }}</h2>
          <p class="text-sm text-ink/65">{{ t('appSettings.appliesSoon') }}</p>
        </div>
        <div class="w-full shrink-0 sm:w-60">
          <Select
            :model-value="mode"
            :label="question"
            hide-label
            :options="modeOptions"
            :status="statuses[`mode:${policy.key}`]?.status"
            :status-text="statuses[`mode:${policy.key}`]?.text"
            @update:model-value="setMode($event as AppPolicyModeName)"
          />
        </div>
      </div>
      <template v-if="policy.choices?.length && mode !== 'nobody'">
        <SettingsRow v-for="c in policy.choices" :key="c.key" :label="localText(c.title)" :description="localText(c.description)">
          <Select
            :model-value="settings.choices[c.key] ?? c.default"
            :label="localText(c.title)"
            hide-label
            :options="choiceOptions(c)"
            :status="statuses[`choice:${c.key}`]?.status"
            :status-text="statuses[`choice:${c.key}`]?.text"
            @update:model-value="setChoice(c, String($event))"
          />
        </SettingsRow>
      </template>
    </Card>

    <!-- Custom policies: rules in order; the first that matches decides. -->
    <template v-if="mode === 'custom'">
      <Card :title="t('appSettings.rulesTitle')" :description="t('appSettings.rulesDescription')" padding="none">
        <template #actions>
          <Button variant="primary" size="sm" @click="edit()">
            <template #leading><Plus /></template>
            {{ t('apps.rules.add') }}
          </Button>
        </template>
        <Table
          inset
          reorderable
          :columns="columns"
          :rows="state.rules"
          row-key="id"
          :caption="t('appSettings.rulesCaption', { policy: localText(policy.title) })"
          @reorder="reorder"
        >
          <template #cell-name="{ row }">
            {{ row.name }}
            <Badge v-if="!row.enabled" size="sm" class="ml-1">{{ t('apps.rules.disabledBadge') }}</Badge>
          </template>
          <template #cell-applies="{ row }">{{ appliesTo(row) }}</template>
          <template #cell-answer="{ row }">
            <Badge size="sm" :color="row.allow ? 'green' : 'basic'">{{ localText(row.allow ? policy.allowLabel : policy.denyLabel) }}</Badge>
          </template>
          <template #cell-actions="{ row, index, move }">
            <Menu :items="menu(row, index, move)" :label="t('common.actionsFor', { name: row.name })" size="sm" />
          </template>
          <template #empty>
            <EmptyState size="sm" :title="t('appSettings.noRules')" :description="t('appSettings.noRulesDescription')" class="p-0" />
          </template>
        </Table>
      </Card>
      <Card :title="t('appSettings.everyoneElse')" :description="t('appSettings.everyoneElseDescription')">
        <Switch
          :model-value="state.everyoneElse"
          :label="localText(policy.allowLabel)"
          :status="statuses[`else:${policy.key}`]?.status"
          :status-text="statuses[`else:${policy.key}`]?.text"
          @update:model-value="setEveryoneElse(!!$event)"
        />
      </Card>
    </template>
  </section>

  <AppSettingRuleSlideover
    v-model:open="editing"
    :org-id="orgId"
    :app-id="appId"
    :policy="policy"
    :options="options"
    :rule="current"
    @saved="reload"
  />

  <ConfirmDialog
    v-model:open="deleteOpen"
    :title="deleting ? t('apps.rules.deleteTitle', { name: deleting.name }) : t('apps.rules.deleteRule')"
    :description="t('apps.rules.deleteDescription')"
    :confirm-label="t('apps.rules.deleteRule')"
    danger
    :status="deleteStatus"
    :loading-text="t('common.deleting')"
    @confirm="remove"
  />
</template>
