import {
  createError,
  defineEventHandler,
  getQuery,
  setResponseHeader,
} from 'h3'
import { equalSecret } from '../../../../modules/integrations/security'

export default defineEventHandler((event) => {
  const query = getQuery(event)
  const secret = process.env.HALL7_META_VERIFY_TOKEN
  if (
    !secret ||
    query['hub.mode'] !== 'subscribe' ||
    typeof query['hub.verify_token'] !== 'string' ||
    !equalSecret(secret, query['hub.verify_token']) ||
    typeof query['hub.challenge'] !== 'string' ||
    !/^\d{1,50}$/.test(query['hub.challenge'])
  )
    throw createError({ statusCode: 403 })
  setResponseHeader(event, 'content-type', 'text/plain; charset=utf-8')
  return query['hub.challenge']
})
