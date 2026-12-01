/**
 * Zero-dependency local Node HTTP server for testing the proxy API without Wrangler.
 * Usage: node src/dev-server.ts
 */
import { createServer } from "node:http";
import { handleRequest } from "./handler.ts";

const port = Number.parseInt(process.env.PORT ?? "8787", 10);

const server = createServer(async (req, res) => {
  try {
    const url = `http://localhost:${port}${req.url ?? "/"}`;
    const webReq = new Request(url, {
      method: req.method ?? "GET",
      headers: req.headers as HeadersInit,
    });
    const webRes = await handleRequest(webReq);

    res.statusCode = webRes.status;
    webRes.headers.forEach((value, key) => {
      res.setHeader(key, value);
    });
    const body = Buffer.from(await webRes.arrayBuffer());
    res.end(body);
  } catch (err) {
    res.statusCode = 500;
    res.setHeader("Content-Type", "application/json");
    res.end(JSON.stringify({ error: String(err) }));
  }
});

server.listen(port, () => {
  console.log(`MTA Visualiser API listening on http://localhost:${port}`);
  console.log(`Try: http://localhost:${port}/api/arrivals?station=mta-602&direction=both`);
});
