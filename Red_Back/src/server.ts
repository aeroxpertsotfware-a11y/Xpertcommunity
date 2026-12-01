import { createApp } from './app.js';
import { env } from './config/env.js';
import { closeMongo, connectMongo } from './db/mongo.js';
import { processRenewals } from './services/wompi.js';

async function main() {
  await connectMongo();
  const server = createApp().listen(env.port, () => {
    console.log(`API escuchando en el puerto ${env.port}`);
  });
  const renewals = setInterval(() => void processRenewals(), 6 * 60 * 60 * 1000);
  void processRenewals();

  const shutdown = () => {
    clearInterval(renewals);
    server.close(() => {
      void closeMongo().finally(() => process.exit(0));
    });
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

main().catch((error: unknown) => {
  console.error('No se pudo iniciar la API:', error);
  process.exit(1);
});

