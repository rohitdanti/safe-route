import { createServer } from "node:http";

import { createApp } from "./app.js";

const DEFAULT_PORT = 4000;

function resolvePort() {
  const parsedPort = Number.parseInt(process.env.PORT ?? `${DEFAULT_PORT}`, 10);

  if (Number.isNaN(parsedPort)) {
    return DEFAULT_PORT;
  }

  return parsedPort;
}

const app = createApp();
const port = resolvePort();
const server = createServer(app);

server.listen(port, () => {
  console.log(`graphql-gateway listening on port ${port}`);
});