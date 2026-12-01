import { createHash, randomBytes, randomInt, randomUUID, timingSafeEqual } from 'node:crypto';
import { Router } from 'express';
import { connectMongo } from '../db/mongo.js';
import { sendEmail } from '../services/email.js';
import { hashPassword } from '../services/auth.js';

const CODE_TTL_MS = 10 * 60 * 1000;
const TOKEN_TTL_MS = 10 * 60 * 1000;
const REQUEST_GAP_MS = 60 * 1000;
const MAX_ATTEMPTS = 5;
const genericRequestMessage =
  'Si el correo esta registrado, recibiras un codigo en los proximos minutos.';

function normalizeEmail(value: unknown) {
  return typeof value === 'string' ? value.trim().toLowerCase() : '';
}

function digest(value: string, salt: string) {
  return createHash('sha256').update(`${salt}:${value}`).digest('hex');
}

function equalDigest(left: string, right: string) {
  const a = Buffer.from(left, 'hex');
  const b = Buffer.from(right, 'hex');
  return a.length === b.length && timingSafeEqual(a, b);
}

function validPassword(value: unknown): value is string {
  return typeof value === 'string' && value.length >= 8 && value.length <= 128;
}

export const passwordRecoveryRouter = Router();

passwordRecoveryRouter.post('/request', async (request, response, next) => {
  const email = normalizeEmail(request.body?.email);
  if (!email || !email.includes('@')) {
    response.status(400).json({ message: 'Escribe un correo electronico valido.' });
    return;
  }

  try {
    const db = await connectMongo();
    const collection = db.collection('password_reset_codes');
    const latest = await collection.findOne(
      { email },
      { sort: { createdAt: -1 }, projection: { createdAt: 1 } },
    );
    if (latest?.createdAt instanceof Date &&
        Date.now() - latest.createdAt.getTime() < REQUEST_GAP_MS) {
      response.status(202).json({ message: genericRequestMessage });
      return;
    }

    const account = await db.collection('user_accounts').findOne({ email });
    const profile = account ? null : await db.collection('pilot_profiles').findOne(
      { email },
      { collation: { locale: 'en', strength: 2 } },
    );
    if (!account && !profile) {
      response.status(202).json({ message: genericRequestMessage });
      return;
    }

    const code = randomInt(0, 1_000_000).toString().padStart(6, '0');
    const salt = randomBytes(16).toString('hex');
    const now = new Date();
    const record = {
      id: randomUUID(),
      email,
      codeHash: digest(code, salt),
      salt,
      attempts: 0,
      verifiedAt: null,
      consumedAt: null,
      resetTokenHash: null,
      createdAt: now,
      expiresAt: new Date(now.getTime() + CODE_TTL_MS),
    };
    await collection.insertOne(record);

    try {
      await sendEmail({
        to: email,
        subject: 'Codigo para recuperar tu cuenta XpertCommunity',
        text: `Tu codigo de recuperacion es ${code}. Vence en 10 minutos.`,
        html: `<div style="background:#071726;padding:32px;font-family:Arial,sans-serif;color:#fff;border-radius:20px"><h2 style="margin:0 0 12px">Recupera tu cuenta</h2><p style="color:#d2dae4">Usa este codigo para cambiar tu contrasena en XpertCommunity:</p><div style="font-size:34px;font-weight:800;letter-spacing:8px;color:#c6ff13;margin:24px 0">${code}</div><p style="color:#aeb9c7">Vence en 10 minutos. Si no solicitaste el cambio, ignora este mensaje.</p></div>`,
      });
    } catch (error) {
      await collection.deleteOne({ id: record.id });
      throw error;
    }
    response.status(202).json({ message: genericRequestMessage });
  } catch (error) {
    next(error);
  }
});

passwordRecoveryRouter.post('/verify', async (request, response, next) => {
  const email = normalizeEmail(request.body?.email);
  const code = typeof request.body?.code === 'string' ? request.body.code.trim() : '';
  if (!email || !/^\d{6}$/.test(code)) {
    response.status(400).json({ message: 'El codigo debe tener 6 digitos.' });
    return;
  }
  try {
    const db = await connectMongo();
    const collection = db.collection('password_reset_codes');
    const record = await collection.findOne(
      { email, consumedAt: null, verifiedAt: null, expiresAt: { $gt: new Date() } },
      { sort: { createdAt: -1 } },
    );
    if (!record || record.attempts >= MAX_ATTEMPTS) {
      response.status(400).json({ message: 'El codigo es invalido o ya vencio.' });
      return;
    }
    const matches = equalDigest(digest(code, record.salt), record.codeHash);
    if (!matches) {
      await collection.updateOne({ _id: record._id }, { $inc: { attempts: 1 } });
      response.status(400).json({ message: 'El codigo es invalido o ya vencio.' });
      return;
    }
    const token = randomBytes(32).toString('base64url');
    const tokenSalt = randomBytes(16).toString('hex');
    await collection.updateOne(
      { _id: record._id },
      { $set: {
        verifiedAt: new Date(),
        resetTokenHash: digest(token, tokenSalt),
        resetTokenSalt: tokenSalt,
        expiresAt: new Date(Date.now() + TOKEN_TTL_MS),
      } },
    );
    response.json({ resetToken: token });
  } catch (error) {
    next(error);
  }
});

passwordRecoveryRouter.post('/reset', async (request, response, next) => {
  const email = normalizeEmail(request.body?.email);
  const token = typeof request.body?.resetToken === 'string' ? request.body.resetToken : '';
  const password = request.body?.password;
  if (!email || !token || !validPassword(password)) {
    response.status(400).json({ message: 'La contrasena debe tener entre 8 y 128 caracteres.' });
    return;
  }
  try {
    const db = await connectMongo();
    const collection = db.collection('password_reset_codes');
    const record = await collection.findOne(
      { email, verifiedAt: { $ne: null }, consumedAt: null, expiresAt: { $gt: new Date() } },
      { sort: { createdAt: -1 } },
    );
    if (!record?.resetTokenHash || !record.resetTokenSalt ||
        !equalDigest(digest(token, record.resetTokenSalt), record.resetTokenHash)) {
      response.status(400).json({ message: 'La autorizacion para cambiar la contrasena vencio.' });
      return;
    }
    const accounts = db.collection('user_accounts');
    const existing = await accounts.findOne({ email });
    const profile = existing ? null : await db.collection('pilot_profiles').findOne(
      { email },
      { collation: { locale: 'en', strength: 2 } },
    );
    const userId = existing?.userId ?? profile?.userId;
    if (!userId) {
      response.status(400).json({ message: 'No encontramos una cuenta asociada a este correo.' });
      return;
    }
    await accounts.updateOne(
      { email },
      {
        $set: {
          userId,
          email,
          name: existing?.name ?? profile?.name ?? '',
          passwordHash: await hashPassword(password),
          active: true,
          updatedAt: new Date(),
        },
        $inc: { sessionVersion: 1 },
        $setOnInsert: { createdAt: new Date() },
      },
      { upsert: true },
    );
    await collection.updateOne({ _id: record._id }, { $set: { consumedAt: new Date() } });
    response.status(204).end();
  } catch (error) {
    next(error);
  }
});
