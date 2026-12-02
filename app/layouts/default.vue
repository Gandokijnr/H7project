<template>
  <div class="min-h-dvh bg-canvas text-ink">
    <a class="sr-only focus:not-sr-only" href="#main">Skip to content</a>
    <header class="border-b border-line">
      <div class="mx-auto max-w-5xl px-6 py-6 sm:px-10">
        <NuxtLink to="/" class="text-lg font-semibold tracking-tight"
          >Hall 7 ERP</NuxtLink
        >
      </div>
    </header>
    <main id="main" class="mx-auto max-w-5xl px-6 py-16 sm:px-10 sm:py-24">
      <slot />
    </main>
  </div>
</template>
