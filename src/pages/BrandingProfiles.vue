<script setup lang="ts">
import { Palette, Pencil, Plus, Settings, Trash2, TriangleAlert } from '@lucide/vue'
import {
  Badge,
  Button,
  type ButtonStatus,
  Card,
  Checkbox,
  ConfirmDialog,
  EmptyState,
  Input,
  PageHeader,
  PageSection,
  Select,
  Slideover,
  Spinner,
  useNotifications,
} from '@thekestongroup/ui'
import { computed, onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute } from 'vue-router'
import { ApiError, api, type BrandingProfile, type MfaRuleOptions } from '../lib/api'
import { useUnsaved } from '../lib/unsaved'

const { t } = useI18n()
const route = useRoute()
const orgId = route.params.orgId as string
const { notify } = useNotifications()
const message = (e: unknown) => (e instanceof Error ? e.message : String(e))

const profiles = ref<BrandingProfile[]>()
const domains = ref<string[]>([])
const options = ref<MfaRuleOptions>()
const error = ref<string>()

async function load() {
  try {
    const [list, dom, opt] = await Promise.all([
      api.brandingProfiles(orgId),
      api.domains(orgId),
      api.conditionalAccessOptions(orgId),
    ])
    profiles.value = list
    domains.value = dom.domains.filter((d) => d.verified).map((d) => d.domain)
    options.value = opt
    error.value = undefined
  } catch (e) {
    error.value = message(e)
  }
}
onMounted(load)

const editing = ref(false)
const current = ref<BrandingProfile>()
const blank = () => ({
  name: '',
  isDefault: false,
  logoUrl: '',
  accentColor: '',
  backgroundColor: '',
  signInTitle: '',
  signInSubtitle: '',
  supportUrl: '',
  domains: [] as string[],
  clientIds: [] as string[],
})
const form = ref(blank())
const errors = ref<Record<string, string | undefined>>({})
const status = ref<ButtonStatus>('idle')

function openEditor(p?: BrandingProfile) {
  current.value = p
  form.value = {
    ...blank(),
    ...(p ? { ...p, domains: [...p.domains], clientIds: [...p.clientIds] } : {}),
  }
  errors.value = {}
  status.value = 'idle'
  editing.value = true
}

const domainOptions = computed(() => domains.value.map((d) => ({ label: d, value: d })))
const appOptions = computed(() => (options.value?.apps ?? []).map((a) => ({ label: a.name, value: a.id, description: a.extra })))

async function save() {
  errors.value = {}
  if (!form.value.name.trim()) errors.value.name = t('branding.nameRequired')
  if (errors.value.name) return
  status.value = 'loading'
  try {
    await api.saveBrandingProfile(orgId, { id: current.value?.id, ...form.value, name: form.value.name.trim() })
    editing.value = false
    await load()
  } catch (e) {
    status.value = 'idle'
    if (e instanceof ApiError && e.field) errors.value[e.field] = e.message
    else notify({ type: 'error', title: t('branding.couldntSave'), description: message(e) })
  }
}

const deleting = ref<BrandingProfile>()
const deleteStatus = ref<ButtonStatus>('idle')
async function remove() {
  if (!deleting.value) return
  deleteStatus.value = 'loading'
  try {
    await api.deleteBrandingProfile(orgId, deleting.value.id)
    deleting.value = undefined
    await load()
  } catch (e) {
    notify({ type: 'error', title: t('branding.couldntDelete'), description: message(e) })
  } finally {
    deleteStatus.value = 'idle'
  }
}

const unsaved = useUnsaved(editing, () => form.value)
</script>

<template>
  <div>
    <PageSection padding="sm" width="narrow" as="div">
      <PageHeader
        :title="t('branding.title')"
        :description="t('branding.description')"
        :breadcrumb="[{ label: t('nav.settings'), icon: Settings }, { label: t('branding.title') }]"
      >
        <template #actions>
          <Button variant="primary" @click="openEditor()">
            <template #leading><Plus /></template>
            {{ t('branding.addProfile') }}
          </Button>
        </template>
      </PageHeader>
    </PageSection>

    <PageSection v-if="error" padding="sm" width="narrow" as="div">
      <Card>
        <EmptyState :icon="TriangleAlert" :title="t('branding.couldntLoad')" :description="error" />
      </Card>
    </PageSection>
    <PageSection v-else-if="!profiles" padding="sm" width="narrow" as="div">
      <div class="flex justify-center py-12"><Spinner :label="t('common.loading')" /></div>
    </PageSection>
    <PageSection v-else padding="sm" width="narrow" as="div">
      <Card>
        <EmptyState
          v-if="!profiles.length"
          size="sm"
          :icon="Palette"
          :title="t('branding.emptyTitle')"
          :description="t('branding.emptyDescription')"
          class="p-0"
        />
        <ul v-else class="flex flex-col divide-y divide-ink/10">
          <li v-for="p in profiles" :key="p.id" class="flex items-center gap-3 py-3 first:pt-0 last:pb-0">
            <span
              class="size-6 shrink-0 rounded-full border border-ink/15"
              :style="{ backgroundColor: p.accentColor || '#2448FF' }"
            />
            <div class="min-w-0 flex-1">
              <div class="flex items-center gap-2">
                <span class="truncate text-sm font-bold">{{ p.name }}</span>
                <Badge v-if="p.isDefault" color="primary" size="sm">{{ t('branding.defaultBadge') }}</Badge>
              </div>
              <p class="truncate text-xs text-ink/65">
                {{ [p.domains.join(', '), p.clientIds.length ? t('branding.appCount', p.clientIds.length) : ''].filter(Boolean).join(' · ') || t('branding.allSignIns') }}
              </p>
            </div>
            <Button size="sm" variant="ghost" @click="openEditor(p)">
              <template #leading><Pencil /></template>
              {{ t('common.change') }}
            </Button>
            <Button size="sm" variant="ghost" @click="deleting = p">
              <template #leading><Trash2 /></template>
              <span class="sr-only">{{ t('common.delete') }}</span>
            </Button>
          </li>
        </ul>
      </Card>
    </PageSection>

    <Slideover
      v-model:open="editing"
      :unsaved-changes="unsaved"
      :title="current ? t('branding.editTitle') : t('branding.addProfile')"
      initial-focus="auto"
    >
      <template #body>
        <form class="flex flex-col gap-4" novalidate @submit.prevent="save">
          <Input v-model="form.name" :label="t('common.name')" autocomplete="off" :error-text="errors.name" />
          <Checkbox v-model="form.isDefault" :label="t('branding.defaultLabel')" :description="t('branding.defaultDescription')" />
          <Input v-model="form.logoUrl" :label="t('branding.logoUrl')" placeholder="https://..." :error-text="errors.logoUrl" />
          <Input v-model="form.accentColor" :label="t('branding.accentColor')" placeholder="#2448FF" :error-text="errors.accentColor" />
          <Input v-model="form.backgroundColor" :label="t('branding.backgroundColor')" placeholder="#F5F5F4" :error-text="errors.backgroundColor" />
          <Input v-model="form.signInTitle" :label="t('branding.signInTitle')" :error-text="errors.signInTitle" />
          <Input v-model="form.signInSubtitle" :label="t('branding.signInSubtitle')" :error-text="errors.signInSubtitle" />
          <Input v-model="form.supportUrl" :label="t('branding.supportUrl')" placeholder="https://..." :error-text="errors.supportUrl" />
          <Select v-model="form.domains" :label="t('branding.domains')" :options="domainOptions" :error-text="errors.domains" multiple searchable />
          <Select v-model="form.clientIds" :label="t('branding.apps')" :options="appOptions" :error-text="errors.clientIds" multiple searchable />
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
      :title="deleting ? t('branding.deleteTitle', { name: deleting.name }) : ''"
      :description="t('branding.deleteDescription')"
      :confirm-label="t('common.delete')"
      danger
      :status="deleteStatus"
      :loading-text="t('common.deleting')"
      @update:open="(v) => !v && (deleting = undefined)"
      @confirm="remove"
    />
  </div>
</template>
