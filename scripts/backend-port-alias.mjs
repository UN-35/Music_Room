import net from "node:net";

const listenHost = process.env.ALIAS_HOST || "0.0.0.0";
const listenPort = Number(process.env.ALIAS_PORT || 3001);
const targetHost = process.env.ALIAS_TARGET_HOST || "127.0.0.1";
const targetPort = Number(process.env.ALIAS_TARGET_PORT || 3000);

if (![listenPort, targetPort].every(Number.isInteger)) {
  throw new Error("Alias ports must be integers");
}

const server = net.createServer((client) => {
  const upstream = net.connect(targetPort, targetHost);
  client.pipe(upstream);
  upstream.pipe(client);
  const close = () => {
    client.destroy();
    upstream.destroy();
  };
  client.on("error", close);
  upstream.on("error", close);
});

server.listen(listenPort, listenHost, () => {
  console.log(
    `Backend evaluation alias ${listenHost}:${listenPort} -> ${targetHost}:${targetPort}`,
  );
});
