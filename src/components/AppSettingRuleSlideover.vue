<script setup lang="ts">
import { Plus } from '@lucide/vue'
import { Button, type ButtonStatus, Chip, Input, RadioGroup, Select, Slideover } from '@thekestongroup/ui'
import { computed, reactive, ref, watch } from 'vue'
import { ApiError, api, type AppPolicyDecl, type AppRuleOptions, type AppSettingRule } from '../lib/api'
import { localText } from '../lib/appSettings'
import { useI18n } from 'vue-i18n'
import { useUnsaved } from '../lib/unsaved'

const { t } = useI18n()

/**
 * Adding or changing a rule for one of an app's policies: a name, who and
 * where it applies to (users, groups, IP addresses: all that are set must
 * match), and the answer then, in the app's words ("Can edit" / "Can't
 * edit"). Anything left empty matches everyone and everywhere.
 */
const props = defineProps<{
  orgId: string
  appId: string
  policy: AppPolicyDecl
  options: AppRuleOptions
  /** The rule being changed; none for a new one. */
  rule?: AppSettingRule
}>()
const open = defineModel<boolean>('open', { default: false })
const emit = defineEmits<{ saved: [] }>()

const blank = () => ({ name: '', answer: 'allow', enabled: true, users: [] as string[], groups: [] as string[], ipRanges: [] as string[] })
const form = reactive(blank())
const errors = reactive<Record<string, string | undefined>>({})
const status = ref<ButtonStatus>('idle')
const newRange = ref('')

watch(open, (isOpen) => {
  if (!isOpen) return
  Object.assign(form, blank(), props.rule ? { ...props.rule, answer: props.rule.allow ? 'allow' : 'deny', users: [...props.rule.users], groups: [...props.rule.groups], ipRanges: [...props.rule.ipRanges] } : {})
  for (const k of Object.keys(errors)) errors[k] = undefined
  newRange.value = ''
  status.value = 'idle'
})

const answer = computed(() => [
  { label: localText(props.policy.allowLabel), value: 'allow' },
  { label: localText(props.policy.denyLabel), value: 'deny' },
])
const userOptions = computed(() => props.options.users.map((u) => ({ label: u.name, value: u.id, description: u.extra })))
const groupOptions = computed(() => props.options.groups.map((g) => ({ label: g.name, value: g.id })))

// IP addresses or ranges: added one at a time, like the password policy's banned words.
function addRange() {
  const v = newRange.value.trim()
  errors.ipRanges = undefined
  if (!v) return
  if (form.ipRanges.includes(v)) {
    errors.ipRanges = t('apps.rule.alreadyListed', { value: v })
    return
  }
  form.ipRanges = [...form.ipRanges, v]
  newRange.value = ''
}
const removeRange = (v: string) => (form.ipRanges = form.ipRanges.filter((r) => r !== v))

async function save() {
  for (const k of Object.keys(errors)) errors[k] = undefined
  if (newRange.value.trim()) addRange()
  if (!form.name.trim()) errors.name = t('apps.rule.nameRequired')
  if (errors.name || errors.ipRanges) return
  status.value = 'loading'
  try {
    const { answer: a, ...rest } = form
    await api.saveAppSettingRule(props.orgId, props.appId, props.policy.key, {
      ...rest,
      id: props.rule?.id,
      name: form.name.trim(),
      allow: a === 'allow',
    })
    open.value = false
    emit('saved')
  } catch (e) {
    status.value = 'idle'
    if (e instanceof ApiError && e.field) errors[e.field] = e.message
    else errors.name = e instanceof Error ? e.message : String(e)
  }
}

// Closing with changes asks first.
const unsaved = useUnsaved(open, () => [form, newRange.value])
</script>

<template>
  <Slideover
    :unsaved-changes="unsaved"
    v-model:open="open"
    :title="rule ? t('apps.rule.changeTitle') : t('apps.rule.addTitle')"
    :description="t('appSettings.ruleDescription', { policy: localText(policy.title) })"
    initial-focus="auto"
  >
    <template #body>
      <form class="flex flex-col gap-4" novalidate @submit.prevent="save">
        <Input v-model="form.name" :label="t('apps.rule.name')" :helper="t('apps.rule.nameHelper')" autocomplete="off" :error-text="errors.name" />
        <Select
          v-model="form.users"
          :label="t('apps.rule.users')"
          :helper="t('apps.rule.usersHelper')"
          :placeholder="t('apps.rule.anyone')"
          :options="userOptions"
          :error-text="errors.users"
          multiple
          searchable
        />
        <Select
          v-model="form.groups"
          :label="t('apps.rule.groups')"
          :helper="t('apps.rule.groupsHelper')"
          :placeholder="t('apps.rule.anyGroup')"
          :options="groupOptions"
          :error-text="errors.groups"
          multiple
          searchable
        />
        <div class="flex flex-col gap-3">
          <div class="flex items-start gap-2">
            <Input
              v-model="newRange"
              :label="t('apps.rule.ipAddresses')"
              :helper="t('apps.rule.ipHelper')"
              autocapitalize="off"
              spellcheck="false"
              :error-text="errors.ipRanges"
              class="flex-1"
              @keydown.enter.prevent="addRange"
            />
            <Button class="mt-6.5 shrink-0" @click="addRange">
              <template #leading><Plus /></template>
              {{ t('common.add') }}
            </Button>
          </div>
          <ul v-if="form.ipRanges.length" class="flex flex-wrap gap-2" :aria-label="t('apps.rule.ipAddresses')">
            <li v-for="r in form.ipRanges" :key="r">
              <Chip removable :remove-label="t('common.removeItem', { name: r })" @remove="removeRange(r)">{{ r }}</Chip>
            </li>
          </ul>
          <p v-else class="text-sm text-ink/65">{{ t('apps.rule.anyAddress') }}</p>
        </div>
        <RadioGroup v-model="form.answer" :label="t('appSettings.then')" :options="answer" />
        <button type="submit" class="hidden" tabindex="-1" aria-hidden="true" />
      </form>
    </template>
    <template #footer="{ close }">
      <Button :disabled="status !== 'idle'" @click="close">{{ t('common.cancel') }}</Button>
      <Button variant="primary" :status="status" :loading-text="t('common.saving')" @click="save">{{ rule ? t('apps.rule.save') : t('apps.rule.add') }}</Button>
    </template>
  </Slideover>
</template>
