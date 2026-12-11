import type { ResultSetHeader, RowDataPacket } from 'mysql2';
import { createApp, start, type ServiceOptions } from '../common/app';
import { pool } from '../common/db';
import { internalFetch, requireAuth, type TokenClaims } from '../common/security';

const opts: ServiceOptions = { name: 'enrollment', defaultPort: 3004, usesDb: true };
const app = createApp(opts);

// Ghi danh vao khoa hoc: hoi course-service xem khoa hoc co ton tai khong
app.post('/enrollments', requireAuth, async (req, res) => {
  const courseId = Number(req.body?.courseId);
  if (!Number.isInteger(courseId) || courseId <= 0) {
    return res.status(400).json({ message: 'courseId must be a positive integer' });
  }
  const user = res.locals.user as TokenClaims;

  let upstream: globalThis.Response;
  try {
    upstream = await internalFetch(`/internal/courses/${courseId}`);
  } catch {
    return res.status(503).json({ message: 'Course service unavailable' });
  }
  if (upstream.status === 404) return res.status(404).json({ message: 'Course not found' });
  if (!upstream.ok) return res.status(502).json({ message: 'Course service error' });

  try {
    const [r] = await pool.execute<ResultSetHeader>(
      'INSERT INTO Enrollments (accountId, courseId) VALUES (?, ?)',
      [Number(user.sub), courseId],
    );
    res.status(201).json({ id: r.insertId, accountId: Number(user.sub), courseId });
  } catch (err: any) {
    if (err.code === 'ER_DUP_ENTRY') return res.status(409).json({ message: 'Already enrolled' });
    throw err;
  }
});

// Khoa hoc toi da ghi danh
app.get('/enrollments/me', requireAuth, async (_req, res) => {
  const user = res.locals.user as TokenClaims;
  const [rows] = await pool.execute<RowDataPacket[]>(
    'SELECT id, courseId, createAt FROM Enrollments WHERE accountId = ? ORDER BY id DESC',
    [Number(user.sub)],
  );
  res.json(rows);
});

start(app, opts).catch((e) => {
  console.error(e);
  process.exit(1);
});
