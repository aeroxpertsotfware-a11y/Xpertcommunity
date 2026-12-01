import { randomBytes, randomUUID } from 'node:crypto';
import { Router } from 'express';
import { connectMongo } from '../db/mongo.js';
import { requireUser } from '../middleware/sessionAuth.js';
import { assertBillingEnvironment, billingMode, chargeSource, createPaymentSource, nextMonth, PLAN_AMOUNT_CENTS, validEvent } from '../services/wompi.js';

export const billingRouter = Router();
const publicBase = () => process.env.PUBLIC_BASE_URL?.replace(/\/$/, '') || '';

billingRouter.get('/tokenize/:token', async (request, response, next) => {
  try {
    assertBillingEnvironment();
    const db = await connectMongo();
    const session = await db.collection('billing_checkout_sessions').findOne({ token: request.params.token, expiresAt: { $gt: new Date() }, usedAt: null });
    if (!session) return void response.status(410).send('Este enlace venció. Regresa a XpertCommunity.');
    const action = `${publicBase()}/api/billing/tokenize/${encodeURIComponent(request.params.token)}/complete`;
    response.type('html').send(`<!doctype html><html lang="es"><head><meta name="viewport" content="width=device-width"><title>XpertCommunity</title><style>body{font-family:Arial;background:#071726;color:white;display:grid;place-items:center;min-height:100vh;margin:0}.card{max-width:420px;padding:32px;text-align:center;background:#102432;border-radius:24px}h1{color:#c6ff13}</style></head><body><div class="card"><h1>XpertCommunity</h1><h2>Suscripción mensual · $7.500 COP</h2><p>Registra tu medio de pago de forma segura con Wompi. XpertCommunity no almacena los datos de tu tarjeta.</p><form method="POST" action="${action}"><script src="https://checkout.wompi.co/widget.js" data-render="button" data-widget-operation="tokenize" data-public-key="${process.env.WOMPI_PUBLIC_KEY ?? ''}"></script></form></div></body></html>`);
  } catch (error) { next(error); }
});

billingRouter.post('/tokenize/:token/complete', async (request, response, next) => {
  try {
    const tokenized = String(request.body?.token ?? request.body?.id ?? '');
    const db = await connectMongo();
    const session = await db.collection('billing_checkout_sessions').findOneAndUpdate({ token: request.params.token, expiresAt: { $gt: new Date() }, usedAt: null }, { $set: { usedAt: new Date() } }, { returnDocument: 'before' });
    if (!session || !tokenized) return void response.status(400).send('No fue posible registrar el medio de pago.');
    const source = await createPaymentSource(tokenized, session.email);
    await db.collection('subscriptions').updateOne({ userId: session.userId }, { $set: { userId: session.userId, email: session.email, plan: 'pilot_monthly', amountInCents: PLAN_AMOUNT_CENTS, paymentSourceId: Number(source.id), paymentMethod: source.type, status: 'pending', cancelAtPeriodEnd: false, updatedAt: new Date() }, $setOnInsert: { createdAt: new Date() } }, { upsert: true });
    await chargeSource(session.userId, session.email, Number(source.id), `xpert-${session.userId}-${randomUUID()}`);
    response.type('html').send('<!doctype html><html><body style="font-family:Arial;background:#071726;color:white;text-align:center;padding:60px"><h1 style="color:#c6ff13">Pago en proceso</h1><p>Puedes regresar a XpertCommunity. Actualizaremos tu suscripción al confirmar el pago.</p></body></html>');
  } catch (error) { next(error); }
});

billingRouter.post('/events', async (request, response, next) => {
  try {
    if (!validEvent(request.body)) return void response.status(401).json({ message: 'Firma inválida' });
    const transaction = request.body?.data?.transaction;
    if (!transaction?.id) return void response.status(200).end();
    const db = await connectMongo();
    const payment = await db.collection('subscription_payments').findOneAndUpdate({ transactionId: transaction.id }, { $set: { status: transaction.status, wompiPayload: transaction, updatedAt: new Date() } }, { returnDocument: 'after' });
    if (payment) {
      const subscriptions = db.collection('subscriptions');
      if (transaction.status === 'APPROVED') await subscriptions.updateOne({ userId: payment.userId }, { $set: { status: 'active', currentPeriodStart: new Date(), currentPeriodEnd: nextMonth(), nextBillingAt: nextMonth(), lastPaymentAt: new Date(), updatedAt: new Date() } });
      if (['DECLINED', 'ERROR', 'VOIDED'].includes(transaction.status)) await subscriptions.updateOne({ userId: payment.userId }, { $set: { status: 'past_due', graceEndsAt: new Date(Date.now() + 5 * 86400000), updatedAt: new Date() } });
    }
    response.status(200).end();
  } catch (error) { next(error); }
});

billingRouter.use(requireUser);
billingRouter.get('/subscription', async (request, response, next) => { try { const db = await connectMongo(); const subscription = await db.collection('subscriptions').findOne({ userId: request.firebaseUserId }, { projection: { paymentSourceId: 0 } }); const payments = await db.collection('subscription_payments').find({ userId: request.firebaseUserId }).sort({ createdAt: -1 }).limit(12).project({ wompiPayload: 0 }).toArray(); response.json({ subscription, payments, billingMode: billingMode(), plan: { id: 'pilot_monthly', name: 'XpertCommunity Piloto', amountInCents: PLAN_AMOUNT_CENTS, currency: 'COP' } }); } catch (error) { next(error); } });
billingRouter.post('/checkout-session', async (request, response, next) => { try { assertBillingEnvironment(); const db = await connectMongo(); const current = await db.collection('subscriptions').findOne({ userId: request.firebaseUserId, status: { $in: ['active', 'pending', 'past_due'] } }); if (current) return void response.status(409).json({ message: 'Ya tienes una suscripción registrada.' }); const token = randomBytes(32).toString('base64url'); await db.collection('billing_checkout_sessions').insertOne({ token, userId: request.firebaseUserId, email: request.authEmail, usedAt: null, createdAt: new Date(), expiresAt: new Date(Date.now() + 15 * 60000) }); response.status(201).json({ url: `${publicBase()}/api/billing/tokenize/${token}` }); } catch (error) { next(error); } });
billingRouter.post('/cancel', async (request, response, next) => { try { const db = await connectMongo(); const result = await db.collection('subscriptions').findOneAndUpdate({ userId: request.firebaseUserId, status: { $in: ['active', 'past_due', 'pending'] } }, { $set: { cancelAtPeriodEnd: true, canceledAt: new Date(), updatedAt: new Date() } }, { returnDocument: 'after', projection: { paymentSourceId: 0 } }); if (!result) return void response.status(404).json({ message: 'No tienes una suscripción activa.' }); response.json(result); } catch (error) { next(error); } });
billingRouter.post('/resume', async (request, response, next) => { try { const db = await connectMongo(); const result = await db.collection('subscriptions').findOneAndUpdate({ userId: request.firebaseUserId, status: { $in: ['active', 'past_due'] } }, { $set: { cancelAtPeriodEnd: false, canceledAt: null, updatedAt: new Date() } }, { returnDocument: 'after', projection: { paymentSourceId: 0 } }); response.json(result); } catch (error) { next(error); } });
