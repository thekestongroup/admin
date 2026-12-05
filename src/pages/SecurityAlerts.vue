<script setup lang="ts">
import { BellRing, ShieldCheck } from '@lucide/vue'
import { AsyncState, Badge, Button, Card, EmptyState, PageHeader, RelativeTime, Select, PageSection } from '@thekestongroup/ui'
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { api, type SecurityAlert } from '../lib/api'

/** Security → Alerts: recent security alerts for this organisation, with filters. */
const { t, te, locale } = useI18n()
const route = useRoute()
const orgId = route.params.orgId as string

const kinds = ['admin_added', 'admin_role_granted', 'mfa_off', 'password_policy_weakened', 'failed_sign_ins', 'account_locked', 'new_country']
const severities = ['critical', 'warning', 'info']
// 'all' rather than '': Select's options can't have an empty value.
const kind = ref('all')
const severity = ref('all')
const kindOptions = computed(() => [
  { label: t('securityAlerts.allKinds'), value: 'all' },
  ...kinds.map((k) => ({ label: t(`securityAlerts.kinds.${k}.label`), value: k }))
])
const severityOptions = computed(() => [
  { label: t('securityAlerts.allSeverities'), value: 'all' },
  ...severities.map((s) => ({ label: t(`securityAlerts.severities.${s}`), value: s }))
])
const items = ref<SecurityAlert[]>([])
const next = ref<string | null>(null)
const loading = ref(true)
const error = ref<string>()

async function load(more = false) {
  loading.value = true
  error.value = undefined
  const q = new URLSearchParams()
  if (kind.value !== 'all') q.set('kind', kind.value)
  if (severity.value !== 'all') q.set('severity', severity.value)
  if (more && next.value) q.set('before', next.value)
  try {
    const out = await api.securityAlerts(orgId, q.size ? `?${q}` : '')
    items.value = more ? [...items.value, ...out.items] : out.items
    next.value = out.next
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e)
  } finally {
    loading.value = false
  }
}
onMounted(() => load())
watch([kind, severity], () => load())

function country(code: string | number | undefined) {
  try {
    return new Intl.DisplayNames([locale.value], { type: 'region' }).of(String(code)) ?? String(code)
  } catch {
    return String(code)
  }
}
const text = (a: SecurityAlert) => {
  const p = { ...a.params, name: a.subjectName, country: country(a.params.country) }
  return te(`securityAlerts.kinds.${a.kind}.text`) ? t(`securityAlerts.kinds.${a.kind}.text`, p) : a.body
}
const tone = (s: string) => (s === 'critical' ? 'red' : s === 'warning' ? 'yellow' : 'basic')
</script>

<template>
  <div>
    <PageSection padding="sm" width="wide" as="div">
      <PageHeader
        :title="t('securityAlerts.title')"
        :description="t('securityAlerts.description')"
        :breadcrumb="[{ label: t('nav.security'), icon: ShieldCheck }, { label: t('securityAlerts.title') }]"
      />
    </PageSection>
    <PageSection padding="sm" width="wide" as="div">
      <div class="flex flex-wrap gap-3">
        <Select v-model="kind" :label="t('securityAlerts.kind')" :options="kindOptions" class="w-64" />
        <Select v-model="severity" :label="t('securityAlerts.severity')" :options="severityOptions" class="w-48" />
      </div>
    </PageSection>
    <PageSection padding="sm" width="wide" as="div">
      <AsyncState card :error="error" :error-title="t('securityAlerts.couldntLoad')" :loading="loading && !items.length" :loading-label="t('common.loading')">
        <Card v-if="!items.length"><EmptyState :icon="BellRing" :title="t('securityAlerts.none')" :description="t('securityAlerts.noneDescription')" /></Card>
        <template v-else>
          <ul class="flex flex-col gap-3">
            <li v-for="a in items" :key="a.id">
              <Card>
                <div class="flex flex-wrap items-center gap-2">
                  <Badge :color="tone(a.severity)">{{ t(`securityAlerts.severities.${a.severity}`) }}</Badge>
                  <span class="font-bold">{{ t(`securityAlerts.kinds.${a.kind}.label`) }}</span>
                  <RelativeTime :date="a.createdAt" class="ml-auto text-sm text-ink/65" />
                </div>
                <p class="mt-1 text-sm">{{ text(a) }}</p>
              </Card>
            </li>
          </ul>
          <div v-if="next"><Button variant="basic" :disabled="loading" @click="load(true)">{{ t('securityAlerts.more') }}</Button></div>
        </template>
      </AsyncState>
    </PageSection>
  </div>
</template>
