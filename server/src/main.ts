import { createFleetServer, listen } from "./server.js";

const requested = Number(process.env.PORT ?? 0);
const server = createFleetServer();
const url = await listen(server, Number.isInteger(requested) && requested >= 0 ? requested : 0);
console.log(`dsh-fleet server listening on ${url.href}`);
