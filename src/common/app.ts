import express, { type Express, type NextFunction, type Request, type Response } from 'express';
import { pool, waitForDb } from './db';

export interface ServiceOptions {
  name: string;
  defaultPort: number;
  usesDb: boolean;
}

// Tao app Express co san /health, log request, xu ly loi chung
export function createApp(opts: ServiceOptions): Express {
  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '100kb' }));

  app.use((req, res, next) => {
    const t0 = Date.now();
    res.on('finish', () => {
      console.log(`${opts.name} ${req.method} ${req.originalUrl} ${res.statusCode} ${Date.now() - t0}ms`);
    });
    next();
  });

  // Health check cho HAProxy: service co DB thi kiem tra DB
  app.get('/health', async (_req, res) => {
    if (!opts.usesDb) return res.status(200).send('ok');
    try {
      await pool.query('SELECT 1');
      res.status(200).send('ok');
    } catch {
      res.status(503).send('db down');
    }
  });

  return app;
}

export function finishApp(app: Express, name: string) {
  app.use((_req, res) => res.status(404).json({ message: 'Not found' }));
  // Express 5 chuyen loi cua handler async vao day
  app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
    console.error(`${name} error:`, err);
    res.status(500).json({ message: 'Server error' });
  });
}

export async function start(app: Express, opts: ServiceOptions) {
  finishApp(app, opts.name);
  if (opts.usesDb) await waitForDb();
  const port = Number(process.env.PORT ?? opts.defaultPort);
  app.listen(port, () => console.log(`${opts.name} service running on :${port}`));
}

export function isString(v: unknown, min = 1, max = 255): v is string {
  return typeof v === 'string' && v.length >= min && v.length <= max;
}
