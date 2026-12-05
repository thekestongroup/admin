<script setup lang="ts">
import { Card, PageHeader, PageSection } from '@thekestongroup/ui'
import { computed } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import KestonAppForm from '../components/KestonAppForm.vue'
import { type KestonAppChanges, kestonApps } from '../lib/api'

const { t } = useI18n()

/** Add a Keston-wide app (TKG Admins, in The Keston Group). */
const route = useRoute()
const router = useRouter()
const orgId = route.params.orgId as string

const trail = computed(() => [{ label: t('nav.apps'), to: `/organisations/${orgId}/apps` }, { label: t('apps.addKestonApp') }])

async function save(body: KestonAppChanges) {
  const res = await kestonApps.create(orgId, body)
  // A web app's secret is shown once, on the app's page.
  await router.push({
    path: `/organisations/${orgId}/apps/${res.app.id}`,
    state: res.clientSecret ? { clientSecret: res.clientSecret } : {},
  })
}
</script>

<template>
  <div>
    <PageSection padding="sm" width="narrow" as="div">
      <PageHeader :breadcrumb="trail" :link-component="RouterLink" :title="t('apps.newKeston.title')" :description="t('apps.newKeston.description')" />
    </PageSection>
    <PageSection padding="sm" width="narrow" as="div">
      <Card>
        <KestonAppForm :submit-label="t('apps.newKeston.submit')" :save="save" />
      </Card>
    </PageSection>
  </div>
</template>
