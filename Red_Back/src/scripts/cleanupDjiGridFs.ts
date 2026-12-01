import { GridFSBucket, MongoClient, ObjectId } from 'mongodb';
import { env } from '../config/env.js';

const execute = process.argv.includes('--execute');
const client = new MongoClient(env.mongodbUri);

async function main() {
  await client.connect();
  const db = client.db(env.mongodbDbName);
  const files = await db.collection('pilot_log_files.files')
    .find(
      { 'metadata.source': 'dji_cloud' },
      { projection: { _id: 1, filename: 1, length: 1, 'metadata.logId': 1 } },
    )
    .toArray();
  const bytes = files.reduce((total, file) => total + Number(file.length ?? 0), 0);

  console.log(`Base de datos: ${env.mongodbDbName}`);
  console.log(`Archivos DJI encontrados: ${files.length}`);
  console.log(`Tamaño lógico recuperable: ${(bytes / 1024 / 1024).toFixed(2)} MB`);

  if (!execute) {
    console.log('Simulación terminada. Usa --execute para realizar la limpieza.');
    return;
  }

  const bucket = new GridFSBucket(db, { bucketName: 'pilot_log_files' });
  let deleted = 0;
  for (const file of files) {
    await bucket.delete(file._id as ObjectId);
    deleted += 1;
  }
  const result = await db.collection('pilot_flight_logs').updateMany(
    { source: 'dji_cloud' },
    { $set: { fileId: null }, $unset: { contentType: '' } },
  );
  console.log(`Archivos DJI eliminados: ${deleted}`);
  console.log(`Registros de vuelo conservados y actualizados: ${result.modifiedCount}`);
}

main()
  .catch((error: unknown) => {
    console.error('No fue posible limpiar GridFS:', error);
    process.exitCode = 1;
  })
  .finally(async () => client.close());
