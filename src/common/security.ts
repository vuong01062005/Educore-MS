import type { NextFunction, Request, Response } from 'express';
import jwt from 'jsonwebtoken';

const JWT_SECRET = process.env.JWT_SECRET ?? '';
const INTERNAL_KEY = process.env.INTERNAL_KEY ?? '';
const INTERNAL_URL = process.env.INTERNAL_URL ?? 'http://10.0.0.30:8080';
export const JWT_TTL_SECONDS = Number(process.env.JWT_TTL_SECONDS ?? 3600);

export interface TokenClaims {
  sub: string; // account id
  email: string;
  name: string;
}

export function signToken(claims: TokenClaims): string {
  if (!JWT_SECRET) throw new Error('JWT_SECRET is not set');
  return jwt.sign(claims, JWT_SECRET, { algorithm: 'HS256', expiresIn: JWT_TTL_SECONDS });
}

// Middleware: bat buoc co "Authorization: Bearer <jwt>", claims luu o res.locals.user
export function requireAuth(req: Request, res: Response, next: NextFunction) {
  const header = req.header('authorization') ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) return res.status(401).json({ message: 'Missing token' });
  try {
    res.locals.user = jwt.verify(token, JWT_SECRET, { algorithms: ['HS256'] }) as TokenClaims;
    next();
  } catch {
    res.status(401).json({ message: 'Invalid or expired token' });
  }
}

// Middleware cho /internal/*: chi service khac (co khoa chung) moi goi duoc
export function requireInternal(req: Request, res: Response, next: NextFunction) {
  if (!INTERNAL_KEY || req.header('x-internal-key') !== INTERNAL_KEY) {
    return res.status(403).json({ message: 'Forbidden' });
  }
  next();
}

// Goi service khac qua frontend noi bo cua HAProxy (VIP:8080), co timeout
export function internalFetch(path: string, init: RequestInit = {}): Promise<globalThis.Response> {
  return fetch(`${INTERNAL_URL}${path}`, {
    ...init,
    headers: {
      'content-type': 'application/json',
      'x-internal-key': INTERNAL_KEY,
      ...(init.headers ?? {}),
    },
    signal: AbortSignal.timeout(3000),
  });
}
