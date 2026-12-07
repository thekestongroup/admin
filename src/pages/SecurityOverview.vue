<script setup lang="ts">
import { CircleCheck, Circle, Gauge, ListTodo, ShieldCheck, Trophy } from '@lucide/vue'
import { AsyncState, Badge, Button, Card, Checkbox, Link, PageHeader, Progress, StatTile, useNotifications, PageSection } from '@thekestongroup/ui'
import { computed, onMounted, ref } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { api, type SecurityDefaults, type SecurityItem } from '../lib/api'

/**
 * Security → Security Overview: the Secure Score worked out by Keston ID, then
 * the recommended settings behind it with a done / not done status, why they
 * matter and an Apply button (or a "How to fix" link for advice).
 */
const { t } = useI18n()
const route = useRoute()
const orgId = route.params.orgId as string
const { notify } = useNotifications()

const state = ref<SecurityDefaults>()
const error = ref<string>()
const selected = ref<string[]>([])
const busy = ref(false)

onMounted(async () => {
  try {
    state.value = await api.securityDefaults(orgId)
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e)
  }
})

const links: Record<string, string> = {
  users: 'users',
  mfa: 'security/mfa',
  password: 'password-policy',
  guests: 'security/guests',
  'sign-ins': 'logs',
}
const linkTo = (i: SecurityItem) => ({
  path: `/organisations/${orgId}/${links[i.link] ?? ''}`,
  query: i.link === 'sign-ins' ? { view: 'sign-ins' } : i.id === 'admins_have_mfa' ? { mfa: 'off', role: 'global_admin' } : {},
})

async function apply(ids: string[]) {
  if (!ids.length) return
  busy.value = true
  try {
    const out = await api.applySecurityDefaults(orgId, ids)
    state.value = out.state
    selected.value = []
    const failed = out.results.filter((r) => r.result === 'failed').length
    notify(
      failed
        ? { type: 'error', title: t('securityOverview.someFailed', failed) }
        : { type: 'success', title: t('securityOverview.applied', out.results.filter((r) => r.result === 'applied').length) },
    )
  } catch (e) {
    notify({ type: 'error', title: t('securityOverview.couldntApply'), description: e instanceof Error ? e.message : String(e) })
  } finally {
    busy.value = false
  }
}

async function markReviewed() {
  busy.value = true
  try {
    state.value = await api.markSignInsReviewed(orgId)
  } catch (e) {
    notify({ type: 'error', title: t('securityOverview.couldntApply'), description: e instanceof Error ? e.message : String(e) })
  } finally {
    busy.value = false
  }
}

// Points: each recommendation's weight, earned when it's done. The score is
// the share of them earned, so these add up to it.
const points = computed(() => {
  const items = state.value?.items ?? []
  const total = items.reduce((n, i) => n + i.weight, 0)
  const earned = items.filter((i) => i.done).reduce((n, i) => n + i.weight, 0)
  return { total, earned, left: total - earned, todo: items.filter((i) => !i.done).length }
})

function toggle(id: string, on: boolean) {
  selected.value = on ? [...selected.value, id] : selected.value.filter((x) => x !== id)
}
</script>

<template>
  <div>
    <PageSection padding="sm" width="narrow" as="div">
      <PageHeader
        :title="t('securityOverview.title')"
        :description="t('securityOverview.description')"
        :breadcrumb="[{ label: t('nav.security'), icon: ShieldCheck }, { label: t('securityOverview.title') }]"
      />
    </PageSection>
    <PageSection padding="sm" width="narrow" as="div">
      <AsyncState card :error="error" :error-title="t('securityOverview.couldntLoad')" :loading="!state" :loading-label="t('common.loading')">
        <div v-if="state" class="grid gap-3 sm:grid-cols-3">
          <StatTile :label="t('securityOverview.score')" :icon="Gauge" :value="`${state.score}%`" data-testid="score">
            <template #footer><Progress :value="state.score" :label="t('securityOverview.score')" /></template>
          </StatTile>
          <StatTile
            :label="t('securityOverview.pointsEarned')"
            :icon="Trophy"
            :value="points.earned"
            :description="t('securityOverview.pointsEarnedDescription', { total: points.total })"
          />
          <StatTile
            :label="t('securityOverview.toDo')"
            :icon="ListTodo"
            :value="points.todo"
            :description="t('securityOverview.toDoDescription', { points: points.left }, points.todo)"
          />
        </div>
      </AsyncState>
    </PageSection>
    <PageSection
      v-if="state"
      padding="sm"
      width="narrow"
      :title="t('securityOverview.recommendations')"
      :description="t('securityOverview.scoreDescription', { done: state.done, total: state.total })"
    >
      <template #actions>
        <Button :disabled="!selected.length || busy" @click="apply(selected)">
          {{ t('securityOverview.applySelected', { count: selected.length }) }}
        </Button>
      </template>
      <ul class="flex flex-col gap-3">
        <li v-for="item in state.items" :key="item.id">
          <Card>
            <div class="flex items-start gap-3">
              <Checkbox
                v-if="item.canApply && !item.done"
                :model-value="selected.includes(item.id)"
                :label="t('securityOverview.select', { name: t(`securityOverview.items.${item.id}.title`) })"
                hide-label
                class="mt-0.5"
                @update:model-value="toggle(item.id, $event === true)"
              />
              <component :is="item.done ? CircleCheck : Circle" v-else class="mt-0.5 size-5 shrink-0" :class="item.done ? 'text-green-fg' : 'text-ink/65'" aria-hidden="true" />
              <div class="min-w-0 flex-1">
                <div class="flex flex-wrap items-center gap-2">
                  <h3 class="text-base font-bold">{{ t(`securityOverview.items.${item.id}.title`) }}</h3>
                  <Badge :color="item.done ? 'green' : 'yellow'">{{ item.done ? t('securityOverview.done') : t('securityOverview.notDone') }}</Badge>
                  <span class="text-xs text-ink/65">{{ t('securityOverview.points', { count: item.weight }) }}</span>
                </div>
                <p class="mt-1 text-sm text-ink/65">{{ t(`securityOverview.items.${item.id}.why`) }}</p>
                <p v-if="!item.done && item.detail?.missing" class="mt-1 text-sm">
                  {{ t('securityOverview.missing', item.detail.missing) }}
                </p>
              </div>
              <div v-if="!item.done" class="flex shrink-0 flex-col items-end gap-2">
                <Button v-if="item.canApply" size="sm" :disabled="busy" @click="apply([item.id])">{{ t('securityOverview.apply') }}</Button>
                <Link v-else :as="RouterLink" :to="linkTo(item)" class="text-sm">{{ t('securityOverview.howToFix') }}</Link>
                <Button v-if="item.canMark" size="sm" variant="basic" :disabled="busy" @click="markReviewed">{{ t('securityOverview.markReviewed') }}</Button>
              </div>
            </div>
          </Card>
        </li>
      </ul>
    </PageSection>
  </div>
</template>
