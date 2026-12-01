import { createHash, timingSafeEqual } from 'node:crypto';
import { connectMongo } from '../db/mongo.js';

export const PLAN_AMOUNT_CENTS = 750000;
export const PLAN_CURRENCY = 'COP';
export type BillingMode = 'disabled' | 'sandbox' | 'live';
export function billingMode(): BillingMode {
  const value = process.env.BILLING_MODE?.trim().toLowerCase();
  return value === 'sandbox' || value === 'live' ? value : 'disabled';
}
export function assertBillingEnvironment() {
  const mode = billingMode();
  if (mode === 'disabled') throw new Error('Las suscripciones todavía no están habilitadas');
  const publicKey = required('WOMPI_PUBLIC_KEY');
  if (mode === 'sandbox' && !publicKey.startsWith('pub_test_')) throw new Error('BILLING_MODE=sandbox requiere llaves de prueba de Wompi');
  if (mode === 'live' && !publicKey.startsWith('pub_prod_')) throw new Error('BILLING_MODE=live requiere llaves de producción de Wompi');
}
const api = () => process.env.WOMPI_API_URL?.trim() || (process.env.WOMPI_PUBLIC_KEY?.includes('_test_') ? 'https://sandbox.wompi.co/v1' : 'https://production.wompi.co/v1');
const required = (name: string) => { const value = process.env[name]?.trim(); if (!value) throw new Error(`${name} no configurada`); return value; };

async function wompi(path: string, init: RequestInit = {}) {
  const response = await fetch(`${api()}${path}`, init);
  const body = await response.json() as Record<string, any>;
  if (!response.ok || body.error) throw new Error(body.error?.reason ?? body.error?.messages?.join(', ') ?? `Wompi ${response.status}`);
  return body.data;
}

export async function acceptanceTokens() {
  const data = await wompi(`/merchants/${required('WOMPI_PUBLIC_KEY')}`);
  return {
    acceptanceToken: data.presigned_acceptance.acceptance_token as string,
    personalAuthToken: data.presigned_personal_data_auth.acceptance_token as string,
  };
}

export async function createPaymentSource(token: string, email: string) {
  assertBillingEnvironment();
  const acceptance = await acceptanceTokens();
  return wompi('/payment_sources', {
    method: 'POST', headers: { Authorization: `Bearer ${required('WOMPI_PRIVATE_KEY')}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ type: 'CARD', token, customer_email: email, acceptance_token: acceptance.acceptanceToken, accept_personal_auth: acceptance.personalAuthToken }),
  });
}

export async function chargeSource(userId: string, email: string, paymentSourceId: number, reference: string) {
  assertBillingEnvironment();
  const signature = createHash('sha256').update(`${reference}${PLAN_AMOUNT_CENTS}${PLAN_CURRENCY}${required('WOMPI_INTEGRITY_SECRET')}`).digest('hex');
  const db = await connectMongo();
  const payments = db.collection('subscription_payments');
  const existing = await payments.findOne({ reference });
  if (existing?.transactionId) return existing;
  await payments.updateOne({ reference }, { $setOnInsert: { userId, email, reference, amountInCents: PLAN_AMOUNT_CENTS, currency: PLAN_CURRENCY, status: 'CREATED', createdAt: new Date() } }, { upsert: true });
  const transaction = await wompi('/transactions', {
    method: 'POST', headers: { Authorization: `Bearer ${required('WOMPI_PRIVATE_KEY')}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ amount_in_cents: PLAN_AMOUNT_CENTS, currency: PLAN_CURRENCY, customer_email: email, reference, payment_source_id: paymentSourceId, payment_method: { installments: 1 }, recurrent: true, signature }),
  });
  await payments.updateOne({ reference }, { $set: { transactionId: transaction.id, status: transaction.status, updatedAt: new Date() } });
  return transaction;
}

function valueAt(source: any, path: string) { return path.split('.').reduce((value, key) => value?.[key], source); }
export function validEvent(body: any) {
  const properties = body?.signature?.properties;
  const checksum = body?.signature?.checksum;
  if (!Array.isArray(properties) || typeof checksum !== 'string') return false;
  const raw = properties.map((path: string) => `${valueAt(body.data, path) ?? ''}`).join('') + `${body.timestamp ?? ''}` + required('WOMPI_EVENTS_SECRET');
  const expected = Buffer.from(createHash('sha256').update(raw).digest('hex'));
  const actual = Buffer.from(checksum);
  return expected.length === actual.length && timingSafeEqual(expected, actual);
}

export function nextMonth(from = new Date()) { const result = new Date(from); result.setUTCMonth(result.getUTCMonth() + 1); return result; }

export async function processRenewals() {
  if (billingMode() === 'disabled') return;
  const db = await connectMongo();
  await db.collection('subscriptions').updateMany(
    { status: 'active', cancelAtPeriodEnd: true, currentPeriodEnd: { $lte: new Date() } },
    { $set: { status: 'canceled', endedAt: new Date(), updatedAt: new Date() } },
  );
  const rows = await db.collection('subscriptions').find({ status: { $in: ['active', 'past_due'] }, cancelAtPeriodEnd: { $ne: true }, nextBillingAt: { $lte: new Date() }, paymentSourceId: { $type: 'number' } }).limit(100).toArray();
  for (const row of rows) {
    const period = new Date(row.nextBillingAt).toISOString().slice(0, 7).replace('-', '');
    try { await chargeSource(row.userId, row.email, row.paymentSourceId, `xpert-${row.userId}-${period}`); }
    catch (error) { console.error('Renovacion Wompi:', row.userId, error); }
  }
}
