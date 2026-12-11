import type { ResultSetHeader, RowDataPacket } from 'mysql2';
import { createApp, isString, start, type ServiceOptions } from '../common/app';
import { pool } from '../common/db';
import { requireAuth, requireInternal, type TokenClaims } from '../common/security';

const opts: ServiceOptions = { name: 'course', defaultPort: 3003, usesDb: true };
const app = createApp(opts);

// Xem khoa hoc: cong khai
app.get('/courses', async (_req, res) => {
  const [rows] = await pool.query<RowDataPacket[]>(
    'SELECT id, title, description, instructorId, createAt FROM Courses ORDER BY id DESC LIMIT 200',
  );
  res.json(rows);
});

app.get('/courses/:id', async (req, res) => {
  const [rows] = await pool.execute<RowDataPacket[]>(
    'SELECT id, title, description, instructorId, createAt FROM Courses WHERE id = ?',
    [req.params.id],
  );
  if (!rows[0]) return res.status(404).json({ message: 'Not found' });
  res.json(rows[0]);
});

// Tao / sua / xoa: can dang nhap, chi giang vien tao ra khoa hoc moi duoc sua
app.post('/courses', requireAuth, async (req, res) => {
  const { title, description } = req.body ?? {};
  if (!isString(title, 1, 200) || (description !== undefined && !isString(description, 0, 5000))) {
    return res.status(400).json({ message: 'Missing or invalid fields' });
  }
  const user = res.locals.user as TokenClaims;
  const [r] = await pool.execute<ResultSetHeader>(
    'INSERT INTO Courses (title, description, instructorId) VALUES (?, ?, ?)',
    [title, description ?? '', Number(user.sub)],
  );
  res.status(201).json({ id: r.insertId, title, description: description ?? '', instructorId: Number(user.sub) });
});

app.put('/courses/:id', requireAuth, async (req, res) => {
  const { title, description } = req.body ?? {};
  if (!isString(title, 1, 200) || (description !== undefined && !isString(description, 0, 5000))) {
    return res.status(400).json({ message: 'Missing or invalid fields' });
  }
  const user = res.locals.user as TokenClaims;
  const [r] = await pool.execute<ResultSetHeader>(
    'UPDATE Courses SET title = ?, description = ? WHERE id = ? AND instructorId = ?',
    [title, description ?? '', req.params.id, Number(user.sub)],
  );
  if (r.affectedRows === 0) return res.status(404).json({ message: 'Not found or not yours' });
  res.json({ id: Number(req.params.id), title, description: description ?? '' });
});

app.delete('/courses/:id', requireAuth, async (req, res) => {
  const user = res.locals.user as TokenClaims;
  const [r] = await pool.execute<ResultSetHeader>(
    'DELETE FROM Courses WHERE id = ? AND instructorId = ?',
    [req.params.id, Number(user.sub)],
  );
  if (r.affectedRows === 0) return res.status(404).json({ message: 'Not found or not yours' });
  res.status(204).end();
});

// Noi bo: enrollment-service kiem tra khoa hoc ton tai
app.get('/internal/courses/:id', requireInternal, async (req, res) => {
  const [rows] = await pool.execute<RowDataPacket[]>(
    'SELECT id, title, instructorId FROM Courses WHERE id = ?',
    [req.params.id],
  );
  if (!rows[0]) return res.status(404).json({ message: 'Not found' });
  res.json(rows[0]);
});

start(app, opts).catch((e) => {
  console.error(e);
  process.exit(1);
});
