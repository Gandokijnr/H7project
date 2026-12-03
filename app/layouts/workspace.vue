<script setup lang="ts">
import { useStaffSession } from '~/features/auth/session'
import { usePermissions } from '~/features/core/data'
import { inventoryAccess, typeAccess } from '#shared/validation/inventory'
import { salesAccess } from '#shared/validation/sales'
import { financeAccess } from '#shared/validation/finance'
import { adminAccess } from '#shared/validation/administration'

const session = useStaffSession()
const { can, global } = usePermissions()
const route = useRoute()
const expanded = ref(true)
const mounted = ref(false)
onMounted(() => {
  mounted.value = true
  expanded.value = window.matchMedia('(min-width: 1024px)').matches
})
const message = ref('')
const links = computed(() =>
  [
    {
      slug: 'customer-portal',
      label: 'Customer portal',
      visible:
        global('portal.manage') || can(...financeAccess, 'relations.view'),
    },
    {
      slug: 'integrations',
      label: 'Integrations',
      visible: global('integrations.manage'),
    },
    { slug: 'my-work', label: 'My work', visible: true },
    {
      slug: 'reporting',
      label: 'Management reporting',
      visible: global('reporting.view'),
    },
    { slug: 'tasks', label: 'Assigned tasks', visible: true },
    { slug: 'hr', label: 'Human Resources', visible: true },
    { slug: 'approvals', label: 'Approval inbox', visible: true },
    {
      slug: 'client-relations',
      label: 'Client Relations',
      visible: can('relations.view'),
    },
    {
      slug: 'administration',
      label: 'Administration',
      visible: can(...adminAccess),
    },
    { slug: 'finance', label: 'Finance', visible: can(...financeAccess) },
    {
      slug: 'sales',
      label: 'Marketing and Sales',
      visible: can(...salesAccess),
    },
    { slug: 'projects', label: 'Projects', visible: can(...inventoryAccess) },
    {
      slug: 'property-types',
      label: 'Property types',
      visible: can(...typeAccess),
    },
    {
      slug: 'workflows',
      label: 'Workflows',
      visible: can(
        'workflows.view',
        'workflows.create',
        'workflows.manage',
        'workflows.submit',
      ),
    },
    {
      slug: 'staff',
      label: 'Staff',
      visible: can('staff.view', 'staff.manage'),
    },
    {
      slug: 'departments',
      label: 'Departments',
      visible: can('departments.view', 'departments.manage'),
    },
    {
      slug: 'roles',
      label: 'Roles and permissions',
      visible: global('roles.view', 'roles.manage'),
    },
    {
      slug: 'settings',
      label: 'System settings',
      visible: global('settings.manage', 'settings.view'),
    },
    { slug: 'audit', label: 'Audit history', visible: global('audit.view') },
  ].filter((link) => link.visible),
)
const mobileLinks = computed(() =>
  [
    { slug: 'my-work', label: 'My work', visible: true },
    { slug: 'tasks', label: 'Tasks', visible: true },
    { slug: 'approvals', label: 'Approvals', visible: true },
    { slug: 'notifications', label: 'Alerts', visible: true },
    { slug: 'sales', label: 'Sales', visible: can(...salesAccess) },
    { slug: 'projects', label: 'Projects', visible: can(...inventoryAccess) },
  ].filter((item) => item.visible),
)
watch(
  () => route.path,
  () => {
    if (mounted.value && !window.matchMedia('(min-width: 1024px)').matches)
      expanded.value = false
  },
)

async function signOut() {
  try {
    await session.logout()
    await navigateTo('/auth/login')
  } catch {
    message.value = 'Sign-out is currently unavailable.'
  }
}
</script>

<template>
  <div class="min-h-dvh bg-canvas text-ink">
    <a class="sr-only focus:not-sr-only" href="#main">Skip to content</a>
    <header
      class="sticky top-0 z-10 flex min-h-16 flex-wrap items-center justify-between gap-3 border-b border-line bg-surface px-4 py-3 sm:px-7"
    >
      <div class="flex items-center gap-4">
        <button
          type="button"
          class="erp-button"
          :aria-expanded="expanded"
          aria-controls="workspace-navigation"
          @click="expanded = !expanded"
        >
          Menu
        </button>
        <NuxtLink to="/workspace/tasks" class="text-lg font-semibold"
          >Hall 7 ERP</NuxtLink
        >
      </div>
      <div v-if="mounted && session.context" class="flex items-center gap-4">
        <NuxtLink
          to="/workspace/notifications"
          class="underline-offset-4 hover:underline"
          >Notifications</NuxtLink
        >
        <details class="relative">
          <summary class="cursor-pointer font-medium">
            {{ session.context.profile.display_name }}
          </summary>
          <div
            class="absolute right-0 mt-3 grid min-w-40 gap-3 rounded-lg border border-line bg-surface p-4 shadow-sm"
          >
            <NuxtLink to="/workspace/profile">Profile</NuxtLink>
            <button class="text-left" type="button" @click="signOut">
              Sign out
            </button>
          </div>
        </details>
      </div>
      <p v-if="message" role="status">{{ message }}</p>
    </header>
    <div v-if="mounted && session.context" class="items-start lg:flex">
      <aside
        v-show="expanded"
        id="workspace-navigation"
        class="border-b border-line px-4 py-5 lg:sticky lg:top-16 lg:min-h-[calc(100dvh-4rem)] lg:w-64 lg:shrink-0 lg:border-r lg:border-b-0"
      >
        <nav
          aria-label="Workspace"
          class="grid gap-1 sm:grid-cols-2 lg:grid-cols-1"
        >
          <NuxtLink
            v-for="link in links"
            :key="link.slug"
            :to="'/workspace/' + link.slug"
            class="rounded-lg px-3 py-2 text-sm font-medium hover:bg-surface"
            :class="{
              'bg-ink text-white hover:bg-ink':
                route.params.section === link.slug,
            }"
          >
            {{ link.label }}
          </NuxtLink>
        </nav>
      </aside>
      <main
        id="main"
        class="mx-auto w-full min-w-0 max-w-6xl px-4 pb-24 pt-6 sm:px-8 lg:py-8"
      >
        <slot />
      </main>
    </div>
    <nav
      v-if="mounted && session.context"
      aria-label="Mobile staff shortcuts"
      class="fixed inset-x-0 bottom-0 z-10 flex justify-around border-t border-line bg-surface px-1 pb-[env(safe-area-inset-bottom)] lg:hidden"
    >
      <NuxtLink
        v-for="link in mobileLinks"
        :key="link.slug"
        :to="'/workspace/' + link.slug"
        class="flex min-h-12 flex-1 items-center justify-center px-1 text-center text-xs font-semibold aria-[current=page]:bg-canvas"
      >
        {{ link.label }}
      </NuxtLink>
    </nav>
    <p v-else class="p-8" role="status">Checking staff session…</p>
  </div>
</template>
