import bcrypt from 'bcryptjs';
import type { ResultSetHeader, RowDataPacket } from 'mysql2';
import { createApp, isString, start, type ServiceOptions } from '../common/app';
import { pool } from '../common/db';
import { requireAuth, requireInternal } from '../common/security';

const opts: ServiceOptions = { name: 'account', defaultPort: 3002, usesDb: true };
const app = createApp(opts);
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

// Dang ky (cong khai)
app.post('/accounts', async (req, res) => {
  const { email, fullName, password } = req.body ?? {};
  if (!isString(email) || !isString(fullName, 1, 100) || !isString(password, 6, 72)) {
    return res.status(400).json({ message: 'Missing or invalid fields (password >= 6 chars)' });
  }
  if (!EMAIL_RE.test(email)) return res.status(400).json({ message: 'Invalid email' });
  try {
    const hash = await bcrypt.hash(password, 10);
    const [result] = await pool.execute<ResultSetHeader>(
      'INSERT INTO Accounts (email, fullName, password) VALUES (?, ?, ?)',
      [email, fullName, hash],
    );
    res.status(201).json({ id: result.insertId, email, fullName });
  } catch (err: any) {
    if (err.code === 'ER_DUP_ENTRY') return res.status(409).json({ message: 'Email already exists' });
    throw err;
  }
});

// Danh sach tai khoan: nay can JWT (ban monolith cu cho xem tu do)
app.get('/accounts', requireAuth, async (_req, res) => {
  const [rows] = await pool.query<RowDataPacket[]>(
    'SELECT id, email, fullName, createAt, updateAt FROM Accounts',
  );
  res.json(rows);
});

// --- Noi bo: chi service khac goi qua VIP:8080 (kem X-Internal-Key) ---

// auth-service dung de kiem tra email/mat khau
app.post('/internal/accounts/verify', requireInternal, async (req, res) => {
  const { email, password } = req.body ?? {};
  if (!isString(email) || !isString(password, 1, 72)) {
    return res.status(400).json({ message: 'Missing fields' });
  }
  const [rows] = await pool.execute<RowDataPacket[]>(
    'SELECT id, email, fullName, password FROM Accounts WHERE email = ?',
    [email],
  );
  const user = rows[0];
  if (!user || !(await bcrypt.compare(password, user.password))) {
    return res.status(401).json({ message: 'Invalid credentials' });
  }
  res.json({ id: user.id, email: user.email, fullName: user.fullName });
});

app.get('/internal/accounts/:id', requireInternal, async (req, res) => {
  const [rows] = await pool.execute<RowDataPacket[]>(
    'SELECT id, email, fullName FROM Accounts WHERE id = ?',
    [req.params.id],
  );
  if (!rows[0]) return res.status(404).json({ message: 'Not found' });
  res.json(rows[0]);
});

start(app, opts).catch((e) => {
  console.error(e);
  process.exit(1);
});
