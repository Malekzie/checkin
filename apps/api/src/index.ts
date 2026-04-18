import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { logger } from 'hono/logger';

const app = new Hono()
  .use('*', logger())
  .use(
    '/api/*',
    cors({
      origin: process.env.WEB_ORIGIN ?? 'http://localhost:5173',
      credentials: true,
    }),
  )
  .get('/health', (c) => c.json({ status: 'ok' }));

export type AppType = typeof app;

export default {
  port: Number(process.env.PORT) || 5000,
  fetch: app.fetch,
};
