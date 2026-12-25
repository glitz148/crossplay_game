import { createGameServer } from './app.js';

const port = Number.parseInt(process.env.PORT ?? '3000', 10);
const host = process.env.HOST ?? '127.0.0.1';
if (!Number.isInteger(port) || port < 0 || port > 65535) {
  throw new Error('PORT must be an integer between 0 and 65535.');
}

const app = createGameServer();
const address = await app.listen(port, host);
console.log(`Echoes // Two listening on http://${host}:${address.port}`);

async function shutdown() {
  await app.close();
  process.exitCode = 0;
}

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
