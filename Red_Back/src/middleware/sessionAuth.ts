import type { NextFunction, Request, Response } from 'express';
import { connectMongo } from '../db/mongo.js';
import { verifyToken } from '../services/auth.js';

declare global {
  namespace Express {
    interface Request { firebaseUserId?: string; authEmail?: string; }
  }
}

export async function requireUser(request: Request, response: Response, next: NextFunction) {
  const authorization = request.header('authorization') ?? '';
  const token = authorization.startsWith('Bearer ') ? authorization.slice(7).trim() : '';
  try {
    const claims = token ? verifyToken(token) : null;
    if (!claims) {
      response.status(401).json({ message: 'La sesión no es válida o venció' });
      return;
    }
    const db = await connectMongo();
    const account = await db.collection('user_accounts').findOne(
      { userId: claims.userId, email: claims.email },
      { projection: { sessionVersion: 1, active: 1 } },
    );
    if (!account || account.active === false || (account.sessionVersion ?? 0) !== claims.sessionVersion) {
      response.status(401).json({ message: 'La sesión no es válida o venció' });
      return;
    }
    request.firebaseUserId = claims.userId;
    request.authEmail = claims.email;
    next();
  } catch (error) { next(error); }
}
