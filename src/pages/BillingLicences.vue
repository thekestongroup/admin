<script setup lang="ts">
import { PageHeader, Spinner, PageSection } from '@thekestongroup/ui'
import { onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import LicenceAllocationsCard from '../components/LicenceAllocationsCard.vue'
import { loadMe, type Me } from '../lib/api'

const { t } = useI18n()

/**
 * Billing > Licences: how many licences the organisation has for each Keston
 * product, and how many are in use. TKG Admins edit them for any
 * organisation, with or without support access (only counts are shown, never
 * people). The organisation's own admins see them read-only.
 */
const orgId = useRoute().params.orgId as string
const me = ref<Me>()
onMounted(async () => {
  me.value = await loadMe().catch(() => undefined)
})
</script>

<template>
  <div>
    <PageSection padding="sm" width="wide" as="div">
      <PageHeader :title="t('billing.licences.title')" :description="t('billing.licences.description')" />
    </PageSection>
    <PageSection v-if="!me" padding="sm" width="wide" as="div">
      <div class="flex justify-center py-12"><Spinner :label="t('common.loading')" /></div>
    </PageSection>
    <template v-else>
      <PageSection padding="sm" width="wide" as="div">
        <LicenceAllocationsCard :org-id="orgId" :can-edit="me.platformAdmin" />
      </PageSection>
      <PageSection v-if="!me.platformAdmin" padding="sm" width="wide" as="div">
        <p class="text-sm text-ink/65">{{ t('billing.licences.kestonManages') }}</p>
      </PageSection>
    </template>
  </div>
</template>
