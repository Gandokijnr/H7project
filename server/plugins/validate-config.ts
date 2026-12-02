import { parseRuntimeConfig } from '../core/config'

export default defineNitroPlugin(() => {
  parseRuntimeConfig(useRuntimeConfig())
})
