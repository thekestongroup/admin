<script setup lang="ts">
import { CalendarClock, Gift, Pencil, TriangleAlert, X } from '@lucide/vue'
import {
  Badge,
  Button,
  type ButtonStatus,
  Card,
  Checkbox,
  ConfirmDialog,
  EmptyState,
  InputDate,
  InputNumber,
  InputTextArea,
  RadioGroup,
  Select,
  Slideover,
  Spinner,
  SummaryList,
  formatDate,
  useNotifications,
} from '@thekestongroup/ui'
import { computed, onMounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { api, limitKeys, type GrantInput, type Plan, type PlanGrant, type PlanLimits } from '../lib/api'

/**
 * Plan (Keston staff only): what an organisation or a personal account is
 * on, every grant giving it (current, future and past), and custom
 * licensing: give a plan, change it (end date, seats, limits, agreed price,
 * note) or end it. Nothing is enforced yet; plans are recorded and put in
 * Keston apps' tokens.
 */
const props = defineProps<{
  orgId: string
  /** A personal account (in the personal organisation); else the organisation. */
  userId?: string
}>()

const { t } = useI18n()
const { notify } = useNotifications()
const message = (e: unknown) => (e instanceof Error ? e.message : String(e))

const plans = ref<Plan[]>([])
const current = ref<{ plan: Plan | null; grant: PlanGrant | null; custom: string[]; limits: PlanLimits }>()
const licences = ref<{ plan: Plan; seats: number | null; assigned: number }[]>([])
const grants = ref<PlanGrant[]>([])
const loading = ref(true)
const loadError = ref<string>()

const personal = computed(() => !!props.userId)
const planById = (id: string) => plans.value.find((p) => p.id === id)

async function load() {
  loading.value = true
  try {
    plans.value = await api.plans()
    if (props.userId) {
      const info = await api.userPlan(props.orgId, props.userId)
      current.value = { ...info.state }
      grants.value = info.grants ?? []
      licences.value = []
    } else {
      const info = await api.organisationPlan(props.orgId)
      current.value = { plan: info.plan.plan, grant: info.plan.grant, custom: [], limits: {} }
      grants.value = info.grants
      licences.value = info.licences
    }
    loadError.value = undefined
  } catch (e) {
    loadError.value = message(e)
  } finally {
    loading.value = false
  }
}
onMounted(load)
watch(() => [props.orgId, props.userId], load)

// ── Showing grants ──────────────────────────────────────────────────────────

const sourceLabel = (g: PlanGrant) => t(`plans.source.${g.source}`)
function state(g: PlanGrant): { label: string; color: 'green' | 'basic' | 'blue' } {
  if (g.active) return { label: t('plans.state.active'), color: 'green' }
  if (!g.endedAt && new Date(g.startsAt) > new Date()) return { label: t('plans.state.starts', { date: formatDate(g.startsAt) }), color: 'blue' }
  return { label: t('plans.state.ended'), color: 'basic' }
}
function length(g: PlanGrant) {
  if (g.endedAt) return t('plans.endedOn', { date: formatDate(g.endedAt) })
  return g.endsAt ? t('plans.until', { date: formatDate(g.endsAt) }) : t('plans.lifetime')
}
function who(g: PlanGrant) {
  if (planById(g.planId)?.kind !== 'licence') return ''
  return g.seats === null ? t('plans.everyone') : t('plans.people', { n: g.seats }, g.seats)
}
const price = (pence: number) => `£${(pence / 100).toFixed(2)}`

const summary = computed(() => {
  const c = current.value
  if (!c?.plan) return []
  const items = [
    { label: t('plans.current'), value: c.plan.name },
    { label: t('plans.how'), value: c.grant ? `${sourceLabel(c.grant)} · ${length(c.grant)}` : t('plans.byDefault') },
  ]
  if (c.custom.length) items.push({ label: t('plans.customLimits'), value: c.custom.map((k) => t(`plans.limit.${k}`)).join(', ') })
  return items
})

// ── Give or change (custom licensing) ───────────────────────────────────────

// Limits are typed in friendly units: minutes, pixels high, and MB.
const unit: Record<(typeof limitKeys)[number], number> = {
  videoMinutes: 1,
  videoHeight: 1,
  videoBytes: 1 << 20,
  attachmentBytes: 1 << 20,
  storageBytes: 1 << 20,
}

const editing = ref<PlanGrant | null>(null)
const formOpen = ref(false)
const form = ref({
  plan: '',
  who: 'everyone' as 'everyone' | 'seats',
  seats: undefined as number | undefined,
  start: 'now' as 'now' | 'date',
  startDate: undefined as string | undefined,
  end: 'lifetime' as 'lifetime' | 'date',
  endDate: undefined as string | undefined,
  customLimits: false,
  limits: {} as Record<string, number | undefined>,
  agreedPrice: false,
  price: undefined as number | undefined,
  note: '',
})
const errors = ref<Record<string, string>>({})

const formPlan = computed(() => planById(editing.value?.planId ?? form.value.plan))
const planOptions = computed(() =>
  plans.value
    .filter((p) => !p.retired && !p.default && (personal.value ? p.kind === 'personal' : p.kind !== 'personal'))
    .map((p) => ({ value: p.id, label: p.name, description: t(`plans.kind.${p.kind}`) })),
)

function startGiving() {
  editing.value = null
  form.value = {
    plan: planOptions.value[0]?.value ?? '',
    who: 'everyone',
    seats: undefined,
    start: 'now',
    startDate: undefined,
    end: 'lifetime',
    endDate: undefined,
    customLimits: false,
    limits: {},
    agreedPrice: false,
    price: undefined,
    note: '',
  }
  errors.value = {}
  formOpen.value = true
}

function startChanging(g: PlanGrant) {
  editing.value = g
  const custom = g.limitsOverride ?? {}
  form.value = {
    plan: g.planId,
    who: g.seats === null ? 'everyone' : 'seats',
    seats: g.seats ?? undefined,
    start: 'now',
    startDate: undefined,
    end: g.endsAt ? 'date' : 'lifetime',
    endDate: g.endsAt?.slice(0, 10),
    customLimits: Object.keys(custom).length > 0,
    limits: Object.fromEntries(limitKeys.map((k) => [k, custom[k] !== undefined ? custom[k]! / unit[k] : undefined])),
    agreedPrice: g.pricePence !== null,
    price: g.pricePence !== null ? g.pricePence / 100 : undefined,
    note: g.note,
  }
  errors.value = {}
  formOpen.value = true
}

// When they turn custom limits on, start from the plan's own numbers.
watch(
  () => form.value.customLimits,
  (on) => {
    if (!on || !formPlan.value) return
    for (const k of limitKeys) {
      if (form.value.limits[k] === undefined && formPlan.value.limits[k] !== undefined) form.value.limits[k] = formPlan.value.limits[k]! / unit[k]
    }
  },
)

function input(): GrantInput | undefined {
  const f = form.value
  const e: Record<string, string> = {}
  const out: GrantInput = {}
  if (!editing.value) {
    out.plan = f.plan
    if (props.userId) out.userId = props.userId
    if (f.start === 'date') {
      if (!f.startDate) e.startDate = t('plans.form.chooseDate')
      else out.startsAt = new Date(f.startDate + 'T00:00:00').toISOString()
    }
  }
  if (formPlan.value?.kind === 'licence') {
    if (f.who === 'everyone') out.everyone = true
    else if (f.seats === undefined || f.seats < 0) e.seats = t('plans.form.chooseSeats')
    else out.seats = f.seats
  }
  if (f.end === 'lifetime') out.lifetime = true
  else if (!f.endDate) e.endDate = t('plans.form.chooseDate')
  else out.endsAt = new Date(f.endDate + 'T23:59:59').toISOString()
  if (f.customLimits) {
    out.limits = {}
    for (const k of limitKeys) {
      const v = f.limits[k]
      if (v !== undefined) out.limits[k] = Math.round(v * unit[k])
    }
  } else if (editing.value?.limitsOverride) out.limits = {}
  if (f.agreedPrice) {
    if (f.price === undefined || f.price < 0) e.price = t('plans.form.choosePrice')
    else out.pricePence = Math.round(f.price * 100)
  } else if (editing.value?.pricePence !== null && editing.value) out.defaultPrice = true
  out.note = f.note
  errors.value = e
  return Object.keys(e).length ? undefined : out
}

const saveStatus = ref<ButtonStatus>('idle')
async function save() {
  const body = input()
  if (!body) return
  saveStatus.value = 'loading'
  try {
    if (editing.value) await api.changeGrant(props.orgId, editing.value.id, body)
    else await api.giveGrant(props.orgId, body)
    formOpen.value = false
    notify({ type: 'success', title: editing.value ? t('plans.changed') : t('plans.given') })
    await load()
  } catch (e) {
    notify({ type: 'error', title: t('plans.couldntSave'), description: message(e) })
  } finally {
    saveStatus.value = 'idle'
  }
}

const ending = ref<PlanGrant | null>(null)
const endOpen = computed({
  get: () => !!ending.value,
  set: (v) => {
    if (!v) ending.value = null
  },
})
const endStatus = ref<ButtonStatus>('idle')
async function end() {
  const g = ending.value!
  endStatus.value = 'loading'
  try {
    await api.endGrant(props.orgId, g.id)
    ending.value = null
    notify({ type: 'success', title: t('plans.ended') })
    await load()
  } catch (e) {
    notify({ type: 'error', title: t('plans.couldntEnd'), description: message(e) })
  } finally {
    endStatus.value = 'idle'
  }
}
const canEnd = (g: PlanGrant) => !g.endedAt && g.source !== 'stripe' && (!g.endsAt || new Date(g.endsAt) > new Date())
</script>

<template>
  <Card>
    <div class="flex flex-col gap-4">
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 class="text-lg font-bold">{{ t('plans.title') }}</h2>
          <p class="text-sm text-ink/65">{{ personal ? t('plans.personalDescription') : t('plans.organisationDescription') }}</p>
        </div>
        <Button v-if="!loading && !loadError" @click="startGiving">
          <template #leading><Gift /></template>
          {{ t('plans.give') }}
        </Button>
      </div>

      <div v-if="loading" class="flex justify-center py-6"><Spinner :label="t('common.loading')" /></div>
      <EmptyState v-else-if="loadError" size="sm" :icon="TriangleAlert" :title="t('plans.couldntLoad')" :description="loadError" />
      <template v-else>
        <SummaryList :items="summary" />

        <div v-if="licences.length" class="flex flex-col gap-2">
          <h3 class="text-sm font-bold">{{ t('plans.licences') }}</h3>
          <ul class="flex flex-col gap-1 text-sm">
            <li v-for="l in licences" :key="l.plan.id">
              <span class="font-bold">{{ l.plan.name }}</span>
              · {{ l.seats === null ? t('plans.everyone') : t('plans.assignedOf', { assigned: l.assigned, seats: l.seats }) }}
            </li>
          </ul>
        </div>

        <div class="flex flex-col gap-2">
          <h3 class="text-sm font-bold">{{ t('plans.history') }}</h3>
          <p v-if="!grants.length" class="text-sm text-ink/65">{{ t('plans.noGrants') }}</p>
          <ul v-else class="flex flex-col divide-y divide-ink/10">
            <li v-for="g in grants" :key="g.id" class="flex flex-wrap items-start justify-between gap-3 py-3">
              <div class="flex min-w-0 flex-col gap-1 text-sm">
                <span class="flex flex-wrap items-center gap-2">
                  <span class="font-bold">{{ planById(g.planId)?.name ?? g.planId }}</span>
                  <Badge :color="state(g).color" size="sm">{{ state(g).label }}</Badge>
                </span>
                <span class="text-ink/65">
                  {{ sourceLabel(g) }} · {{ length(g) }}<template v-if="who(g)"> · {{ who(g) }}</template>
                  <template v-if="g.limitsOverride && Object.keys(g.limitsOverride).length"> · {{ t('plans.customLimits') }}</template>
                  <template v-if="g.pricePence !== null"> · {{ t('plans.agreedPrice', { price: price(g.pricePence) }) }}</template>
                </span>
                <span v-if="g.note" class="text-ink/65 italic">“{{ g.note }}”</span>
              </div>
              <div v-if="canEnd(g)" class="flex gap-2">
                <Button size="sm" @click="startChanging(g)">
                  <template #leading><Pencil /></template>
                  {{ t('plans.change') }}
                </Button>
                <Button size="sm" @click="ending = g">
                  <template #leading><X /></template>
                  {{ t('plans.end') }}
                </Button>
              </div>
            </li>
          </ul>
        </div>
      </template>
    </div>

    <Slideover
      v-model:open="formOpen"
      :title="editing ? t('plans.form.changeTitle', { plan: formPlan?.name ?? '' }) : t('plans.form.giveTitle')"
      :description="t('plans.form.description')"
    >
      <template #body>
        <form class="flex flex-col gap-5" @submit.prevent="save">
          <Select v-if="!editing" v-model="form.plan" :label="t('plans.form.plan')" :options="planOptions" />

          <template v-if="formPlan?.kind === 'licence'">
            <RadioGroup
              v-model="form.who"
              :label="t('plans.form.who')"
              :options="[
                { value: 'everyone', label: t('plans.everyone'), description: t('plans.form.everyoneHelp') },
                { value: 'seats', label: t('plans.form.someone') },
              ]"
            />
            <InputNumber v-if="form.who === 'seats'" v-model="form.seats" :label="t('plans.form.seats')" :min="0" :error-text="errors.seats" />
          </template>

          <template v-if="!editing">
            <RadioGroup
              v-model="form.start"
              :label="t('plans.form.starts')"
              :options="[
                { value: 'now', label: t('plans.form.now') },
                { value: 'date', label: t('plans.form.onDate') },
              ]"
            />
            <InputDate v-if="form.start === 'date'" v-model="form.startDate" :label="t('plans.form.startDate')" locale="en-GB" :error-text="errors.startDate" />
          </template>

          <RadioGroup
            v-model="form.end"
            :label="t('plans.form.ends')"
            :options="[
              { value: 'lifetime', label: t('plans.lifetime'), description: t('plans.form.lifetimeHelp') },
              { value: 'date', label: t('plans.form.onDate') },
            ]"
          />
          <InputDate v-if="form.end === 'date'" v-model="form.endDate" :label="t('plans.form.endDate')" locale="en-GB" :error-text="errors.endDate" />

          <template v-if="formPlan?.kind !== 'organisation'">
            <Checkbox v-model="form.customLimits" :label="t('plans.form.customLimits')" :description="t('plans.form.customLimitsHelp')" />
            <div v-if="form.customLimits" class="grid gap-4 sm:grid-cols-2">
              <InputNumber
                v-for="k in limitKeys"
                :key="k"
                v-model="form.limits[k]"
                :label="t(`plans.limitUnit.${k}`)"
                :min="0"
              />
            </div>
          </template>

          <Checkbox v-model="form.agreedPrice" :label="t('plans.form.agreedPrice')" :description="t('plans.form.agreedPriceHelp')" />
          <InputNumber
            v-if="form.agreedPrice"
            v-model="form.price"
            :label="t('plans.form.price')"
            :min="0"
            :step="0.01"
            :format-options="{ style: 'currency', currency: 'GBP' }"
            locale="en-GB"
            :error-text="errors.price"
          />

          <InputTextArea v-model="form.note" :label="t('plans.form.note')" :helper="t('plans.form.noteHelp')" :max-length="500" />
        </form>
      </template>
      <template #footer="{ close }">
        <Button @click="close">{{ t('common.cancel') }}</Button>
        <Button variant="primary" :status="saveStatus" :loading-text="t('plans.form.saving')" @click="save">
          <template #leading><CalendarClock /></template>
          {{ editing ? t('plans.form.saveChange') : t('plans.give') }}
        </Button>
      </template>
    </Slideover>

    <ConfirmDialog
      v-model:open="endOpen"
      :title="t('plans.endTitle', { plan: (ending && planById(ending.planId)?.name) || '' })"
      :description="t('plans.endDescription')"
      :confirm-label="t('plans.end')"
      danger
      :status="endStatus"
      :loading-text="t('plans.ending')"
      @confirm="end"
    />
  </Card>
</template>
