import crypto from 'node:crypto';
import { MongoClient } from 'mongodb';
import { env } from '../config/env.js';

const client = new MongoClient(env.mongodbUri);

function anonymous(value: unknown) {
  return crypto.createHash('sha256').update(String(value ?? '')).digest('hex').slice(0, 8);
}

async function main() {
  await client.connect();
  const db = client.db(env.mongodbDbName);
  const connections = await db.collection('pilot_dji_connections')
    .find({}, {
      projection: {
        ownerId: 1,
        account: 1,
        accountKey: 1,
        sessionToken: 1,
        syncing: 1,
        lastSyncAt: 1,
        lastError: 1,
      },
    })
    .toArray();

  for (const connection of connections) {
    const ownerId = String(connection.ownerId ?? '');
    const djiAccount = String(connection.accountKey ?? connection.account ?? '').trim().toLowerCase();
    const [accountLogs, ownerLogs, statuses, latest] = await Promise.all([
      db.collection('pilot_flight_logs').countDocuments({ ownerId, source: 'dji_cloud', djiAccount }),
      db.collection('pilot_flight_logs').countDocuments({ ownerId, source: 'dji_cloud' }),
      db.collection('pilot_flight_logs').aggregate([
        { $match: { ownerId, source: 'dji_cloud', djiAccount } },
        { $group: { _id: '$downloadStatus', total: { $sum: 1 } } },
      ]).toArray(),
      db.collection('pilot_flight_logs').findOne(
        { ownerId, source: 'dji_cloud', djiAccount },
        {
          sort: { flownAt: -1, addedAt: -1 },
          projection: {
            durationSec: 1,
            parserVersion: 1,
            metadataSource: 1,
            metadataValid: 1,
            batteryPercent: 1,
            satellites: 1,
            aircraftModel: 1,
          },
        },
      ),
    ]);
    console.log(JSON.stringify({
      user: anonymous(ownerId),
      account: anonymous(djiAccount),
      connected: Boolean(connection.sessionToken),
      syncing: Boolean(connection.syncing),
      accountLogs,
      ownerLogs,
      statuses,
      latest: latest ? {
        durationSec: latest.durationSec ?? null,
        parserVersion: latest.parserVersion ?? null,
        metadataSource: latest.metadataSource ?? null,
        metadataValid: latest.metadataValid ?? null,
        batteryPercent: latest.batteryPercent ?? null,
        satellites: latest.satellites ?? null,
        aircraftModel: latest.aircraftModel ?? null,
      } : null,
      lastSyncAt: connection.lastSyncAt ?? null,
      lastError: connection.lastError ? String(connection.lastError).slice(0, 240) : '',
    }));
  }
}

main()
  .catch((error: unknown) => {
    console.error(error);
    process.exitCode = 1;
  })
  .finally(async () => client.close());
