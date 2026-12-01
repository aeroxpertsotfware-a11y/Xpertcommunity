import { randomUUID } from 'node:crypto';
import { Router } from 'express';
import { connectMongo } from '../db/mongo.js';
import { hashPassword, issueToken, verifyPassword } from '../services/auth.js';
import { requireUser } from '../middleware/sessionAuth.js';

export const authRouter = Router();
const emailOf = (value: unknown) => typeof value === 'string' ? value.trim().toLowerCase() : '';
const validPassword = (value: unknown): value is string => typeof value === 'string' && value.length >= 8 && value.length <= 128;

authRouter.post('/register', async (request, response, next) => {
  const email = emailOf(request.body?.email);
  const password = request.body?.password;
  const name = typeof request.body?.name === 'string' ? request.body.name.trim() : '';
  if (!email.includes('@') || !validPassword(password) || !name) {
    response.status(400).json({ message: 'Completa nombre, correo y una contraseña de al menos 8 caracteres.' }); return;
  }
  try {
    const db = await connectMongo();
    const accounts = db.collection('user_accounts');
    if (await accounts.findOne({ email })) {
      response.status(409).json({ message: 'Este correo ya tiene una cuenta.' }); return;
    }
    const legacyProfile = await db.collection('pilot_profiles').findOne(
      { email },
      { collation: { locale: 'en', strength: 2 } },
    );
    const userId = typeof legacyProfile?.userId === 'string' ? legacyProfile.userId : randomUUID();
    const now = new Date();
    const account = { userId, email, name, passwordHash: await hashPassword(password), sessionVersion: 0, active: true, createdAt: now, updatedAt: now };
    await accounts.insertOne(account);
    const token = issueToken(userId, email, 0);
    response.status(201).json({ token, user: { uid: userId, email, displayName: name } });
  } catch (error) {
    if ((error as { code?: number }).code === 11000) { response.status(409).json({ message: 'Este correo ya tiene una cuenta.' }); return; }
    next(error);
  }
});

authRouter.post('/login', async (request, response, next) => {
  const email = emailOf(request.body?.email);
  const password = typeof request.body?.password === 'string' ? request.body.password : '';
  try {
    const db = await connectMongo();
    const account = await db.collection('user_accounts').findOne({ email, active: { $ne: false } });
    if (!account || !await verifyPassword(password, String(account.passwordHash ?? ''))) {
      response.status(401).json({ message: 'El correo o la contraseña no son correctos.' }); return;
    }
    const token = issueToken(account.userId, account.email, account.sessionVersion ?? 0);
    response.json({ token, user: { uid: account.userId, email: account.email, displayName: account.name ?? '' } });
  } catch (error) { next(error); }
});

authRouter.get('/session', requireUser, async (request, response, next) => {
  try {
    const db = await connectMongo();
    const account = await db.collection('user_accounts').findOne({ userId: request.firebaseUserId });
    response.json({ user: { uid: account?.userId, email: account?.email, displayName: account?.name ?? '' } });
  } catch (error) { next(error); }
});
