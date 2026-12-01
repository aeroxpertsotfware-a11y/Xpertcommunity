import { MongoClient } from 'mongodb';
import { env } from '../config/env.js';

const client = new MongoClient(env.mongodbUri);
let databasePromise: ReturnType<typeof initializeMongo> | null = null;

async function initializeMongo() {
  await client.connect();
  const db = client.db(env.mongodbDbName);
  await db.command({ ping: 1 });
  try {
    const flightLogs = db.collection('pilot_flight_logs');
    const indexes = await flightLogs.indexes();
    if (indexes.some((index) => index.name === 'unique_owner_dji_flight')) {
      await flightLogs.dropIndex('unique_owner_dji_flight');
    }
    await Promise.all([
      db.collection('pilot_profiles').createIndex(
        { userId: 1 },
        { unique: true, name: 'unique_profile_user' },
      ),
      db.collection('pilot_aircraft').createIndex(
        { ownerId: 1, id: 1 },
        { unique: true, name: 'unique_owner_aircraft' },
      ),
      db.collection('pilot_flight_logs').createIndex(
        { ownerId: 1, aircraftId: 1, addedAt: -1 },
        { name: 'owner_aircraft_logs' },
      ),
      flightLogs.createIndex(
        { ownerId: 1, source: 1, djiAccount: 1, externalId: 1 },
        {
          unique: true,
          name: 'unique_owner_dji_account_flight',
          partialFilterExpression: {
            source: 'dji_cloud',
            djiAccount: { $type: 'string' },
            externalId: { $type: 'string' },
          },
        },
      ),
      db.collection('pilot_dji_connections').createIndex(
        { ownerId: 1 },
        { unique: true, name: 'unique_owner_dji_connection' },
      ),
      db.collection('career_applications').createIndex(
        { userId: 1 },
        { unique: true, name: 'unique_career_application_user' },
      ),
      db.collection('career_applications').createIndex(
        { status: 1, role: 1, updatedAt: -1 },
        { name: 'career_application_status_role' },
      ),
      db.collection('password_reset_codes').createIndex(
        { expiresAt: 1 },
        { expireAfterSeconds: 0, name: 'expire_password_reset_codes' },
      ),
      db.collection('user_accounts').createIndex(
        { email: 1 },
        { unique: true, name: 'unique_user_account_email' },
      ),
      db.collection('subscriptions').createIndex(
        { userId: 1 },
        { unique: true, name: 'unique_subscription_user' },
      ),
      db.collection('subscription_payments').createIndex(
        { reference: 1 },
        { unique: true, name: 'unique_subscription_payment_reference' },
      ),
      db.collection('billing_checkout_sessions').createIndex(
        { expiresAt: 1 },
        { expireAfterSeconds: 0, name: 'expire_billing_checkout_sessions' },
      ),
      db.collection('user_accounts').createIndex(
        { userId: 1 },
        { unique: true, name: 'unique_user_account_id' },
      ),
      db.collection('password_reset_codes').createIndex(
        { email: 1, createdAt: -1 },
        { name: 'password_reset_email_created' },
      ),
    ]);
  } catch (error) {
    if ((error as { code?: number }).code !== 8000) throw error;
    console.warn(
      'MongoDB Atlas alcanzó su cuota: la API iniciará en modo de solo lectura hasta liberar espacio.',
    );
  }
  return db;
}

export async function connectMongo() {
  databasePromise ??= initializeMongo().catch((error) => {
    databasePromise = null;
    throw error;
  });
  return databasePromise;
}

export async function closeMongo() {
  databasePromise = null;
  await client.close();
}
