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
const navigation = computed(() =>
  [
    {
      label: 'Daily work',
      links: [
        {
          slug: 'my-work',
          label: 'My work',
          description: 'See your deadlines and assigned records.',
          visible: true,
        },
        {
          slug: 'tasks',
          label: 'Assigned tasks',
          description: 'Track and update your tasks.',
          visible: true,
        },
        {
          slug: 'approvals',
          label: 'Approval inbox',
          description: 'Review items awaiting your decision.',
          visible: true,
        },
        {
          slug: 'notifications',
          label: 'Notifications',
          description: 'Read alerts and reminders.',
          visible: true,
        },
      ],
    },
    {
      label: 'Sales and client service',
      links: [
        {
          slug: 'sales',
          label: 'Marketing and Sales',
          description: 'Manage leads, inspections and offers.',
          visible: can(...salesAccess),
        },
        {
          slug: 'client-relations',
          label: 'Client Relations',
          description: 'Handle complaints and support tickets.',
          visible: can('relations.view'),
        },
        {
          slug: 'customer-portal',
          label: 'Customer portal',
          description: 'Manage access and review submissions.',
          visible:
            global('portal.manage') || can(...financeAccess, 'relations.view'),
        },
      ],
    },
    {
      label: 'Property and construction',
      links: [
        {
          slug: 'projects',
          label: 'Projects and inventory',
          description: 'Manage developments, units and site work.',
          visible: can(...inventoryAccess),
        },
        {
          slug: 'property-types',
          label: 'Property types',
          description: 'Configure property categories.',
          visible: can(...typeAccess),
        },
      ],
    },
    {
      label: 'Finance and documents',
      links: [
        {
          slug: 'finance',
          label: 'Finance',
          description: 'Manage purchases, payments and receipts.',
          visible: can(...financeAccess),
        },
        {
          slug: 'administration',
          label: 'Administration',
          description: 'Handle KYC, documents and allocations.',
          visible: can(...adminAccess),
        },
      ],
    },
    {
      label: 'People and organization',
      links: [
        {
          slug: 'hr',
          label: 'Human Resources',
          description: 'Manage HR records, leave and onboarding.',
          visible: true,
        },
        {
          slug: 'staff',
          label: 'Staff accounts',
          description: 'Manage staff invitations and accounts.',
          visible: can('staff.view', 'staff.manage'),
        },
        {
          slug: 'departments',
          label: 'Departments',
          description: 'Manage teams and department heads.',
          visible: can('departments.view', 'departments.manage'),
        },
      ],
    },
    {
      label: 'Reports and controls',
      links: [
        {
          slug: 'reporting',
          label: 'Management reporting',
          description: 'Review KPIs and export reports.',
          visible: global('reporting.view'),
        },
        {
          slug: 'workflows',
          label: 'Workflow setup',
          description: 'Configure and publish approval workflows.',
          visible: can(
            'workflows.view',
            'workflows.create',
            'workflows.manage',
            'workflows.submit',
          ),
        },
        {
          slug: 'roles',
          label: 'Roles and permissions',
          description: 'Control who can see and do what.',
          visible: global('roles.view', 'roles.manage'),
        },
        {
          slug: 'integrations',
          label: 'Integrations',
          description: 'Configure providers and monitor jobs.',
          visible: global('integrations.manage'),
        },
        {
          slug: 'settings',
          label: 'System settings',
          description: 'Update organization settings.',
          visible: global('settings.manage', 'settings.view'),
        },
        {
          slug: 'audit',
          label: 'Audit history',
          description: 'Review recorded changes and actions.',
          visible: global('audit.view'),
        },
      ],
    },
  ]
    .map((group) => ({
      ...group,
      links: group.links.filter((link) => link.visible),
    }))
    .filter((group) => group.links.length),
)
const openGroup = ref<string | null>(null)
watch(
  () =>
    navigation.value.find((group) =>
      group.links.some((link) => link.slug === route.params.section),
    )?.label ?? navigation.value[0]?.label,
  (label) => {
    openGroup.value = label ?? null
  },
  { immediate: true },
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
        class="border-b border-line px-4 py-5 lg:sticky lg:top-16 lg:max-h-[calc(100dvh-4rem)] lg:w-72 lg:shrink-0 lg:overflow-y-auto lg:border-r lg:border-b-0"
      >
        <nav aria-label="Workspace" class="grid gap-2">
          <section
            v-for="(group, index) in navigation"
            :key="group.label"
            :aria-labelledby="'workspace-group-' + index"
          >
            <h2 :id="'workspace-group-' + index" class="text-sm font-semibold">
              <button
                type="button"
                class="flex w-full items-center justify-between gap-2 rounded-lg border border-line px-3 py-3 text-left hover:bg-surface"
                :aria-expanded="openGroup === group.label"
                :aria-controls="'workspace-links-' + index"
                @click="
                  openGroup = openGroup === group.label ? null : group.label
                "
              >
                {{ group.label }}
                <span aria-hidden="true" class="text-muted">{{
                  openGroup === group.label ? '−' : '+'
                }}</span>
              </button>
            </h2>
            <ul
              :id="'workspace-links-' + index"
              v-show="openGroup === group.label"
              class="mt-1 space-y-1"
            >
              <li v-for="link in group.links" :key="link.slug">
                <NuxtLink
                  :to="'/workspace/' + link.slug"
                  :aria-describedby="'workspace-description-' + link.slug"
                  class="block rounded-lg px-3 py-2 text-sm font-semibold"
                  :class="
                    route.params.section === link.slug
                      ? 'bg-ink text-white'
                      : 'hover:bg-surface'
                  "
                >
                  {{ link.label }}
                  <span
                    :id="'workspace-description-' + link.slug"
                    aria-hidden="true"
                    class="mt-0.5 block text-xs font-normal"
                    :class="
                      route.params.section === link.slug
                        ? 'text-white/90'
                        : 'text-muted'
                    "
                    >{{ link.description }}</span
                  >
                </NuxtLink>
              </li>
            </ul>
          </section>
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
