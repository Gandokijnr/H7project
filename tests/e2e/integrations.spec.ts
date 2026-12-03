import { expect, test } from '@playwright/test'

test('integration administration, worker and external intake reject missing credentials', async ({
  request,
}) => {
  for (const endpoint of ['admin', 'worker']) {
    const response = await request.get('/api/v1/integrations/' + endpoint)
    expect(response.status()).toBe(401)
  }
  const intake = await request.post('/api/v1/integrations/intake/website', {
    data: {
      eventId: 'test-1',
      name: 'Untrusted lead',
      email: 'nobody@example.test',
    },
  })
  expect(intake.status()).toBe(401)
  for (const webhook of ['resend', 'meta']) {
    const response = await request.post(
      '/api/v1/integrations/webhooks/' + webhook,
      { data: {} },
    )
    expect(response.status()).toBe(401)
  }
})
