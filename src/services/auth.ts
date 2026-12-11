import { createApp, isString, start, type ServiceOptions } from '../common/app';
import { JWT_TTL_SECONDS, internalFetch, requireAuth, signToken } from '../common/security';

// Auth khong co DB: hoi account-service xem mat khau dung khong, roi cap JWT
const opts: ServiceOptions = { name: 'auth', defaultPort: 3001, usesDb: false };
const app = createApp(opts);

app.post('/auth/login', async (req, res) => {
  const { email, password } = req.body ?? {};
  if (!isString(email) || !isString(password, 1, 72)) {
    return res.status(400).json({ message: 'Missing fields' });
  }

  let upstream: globalThis.Response;
  try {
    upstream = await internalFetch('/internal/accounts/verify', {
      method: 'POST',
      body: JSON.stringify({ email, password }),
    });
  } catch {
    return res.status(503).json({ message: 'Account service unavailable' });
  }
  if (upstream.status === 401) return res.status(401).json({ message: 'Invalid credentials' });
  if (!upstream.ok) return res.status(502).json({ message: 'Account service error' });

  const user = (await upstream.json()) as { id: number; email: string; fullName: string };
  const token = signToken({ sub: String(user.id), email: user.email, name: user.fullName });
  res.json({ ...user, token, tokenType: 'Bearer', expiresIn: JWT_TTL_SECONDS });
});

// Xem thong tin trong token cua minh
app.get('/auth/me', requireAuth, (_req, res) => {
  res.json(res.locals.user);
});

start(app, opts).catch((e) => {
  console.error(e);
  process.exit(1);
});
