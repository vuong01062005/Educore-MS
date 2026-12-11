import mysql from 'mysql2/promise';

// MySQL 8.4 tao user bang caching_sha2_password. Qua MySQL Router (khong TLS) mysql2 phai duoc
// phep lay khoa RSA cua server, neu khong se loi PUBLIC_KEY_RETRIEVAL_NOT_ALLOWED.
// Mang 10.0.0.x la mang rieng, cong 3306 chi mo cho sg-web nen chap nhan duoc.
//   DB_ALLOW_PUBLIC_KEY=0  tat tinh nang tren (khi do hay bat DB_SSL=1)
//   DB_SSL=1               ma hoa ket noi bang TLS (chung chi tu ky, khong xac minh CA)
const allowPublicKeyRetrieval = process.env.DB_ALLOW_PUBLIC_KEY !== '0';
const useSsl = process.env.DB_SSL === '1';

// Moi service co pool rieng, tro vao MySQL Router cua may web (127.0.0.1:6446)
export const pool = mysql.createPool({
  host: process.env.DB_HOST ?? '127.0.0.1',
  port: Number(process.env.DB_PORT ?? 6446),
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  waitForConnections: true,
  connectionLimit: 10,
  enableKeepAlive: true,
  connectTimeout: 5000,
  allowPublicKeyRetrieval,
  ...(useSsl ? { ssl: { rejectUnauthorized: false } } : {}),
});

// MySQL / Router co the khoi dong cham hon app, nen thu lai nhieu lan
export async function waitForDb(retries = 60, delayMs = 3000): Promise<void> {
  for (let i = 1; i <= retries; i++) {
    try {
      await pool.query('SELECT 1');
      console.log('MySQL connected');
      return;
    } catch (err: any) {
      // In ly do that de de chan doan (sai mat khau, Router chua len, ...)
      console.log(`MySQL not ready (${i}/${retries}): ${err.code ?? ''} ${err.message ?? err}`);
      await new Promise((r) => setTimeout(r, delayMs));
    }
  }
  throw new Error('Cannot connect to MySQL');
}
