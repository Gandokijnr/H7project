import { apiHandler } from '../../../core/api'

export default apiHandler('health.live', () => ({ status: 'alive' as const }))
