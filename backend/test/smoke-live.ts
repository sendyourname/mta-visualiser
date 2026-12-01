import { handleRequest } from "../src/handler.ts";

const stationId = process.argv[2] ?? "mta-602"; // 14 St-Union Sq
const res = await handleRequest(
  new Request(`https://local.test/api/arrivals?station=${stationId}&direction=both&limit=10&fresh=1`)
);

if (!res.ok) {
  console.error("Smoke test failed:", res.status, await res.text());
  process.exit(1);
}

const data = (await res.json()) as {
  station: { id: string; name: string; routes: string[] };
  fetchedAt: number;
  staleFeeds: string[];
  arrivals: Array<{
    route: string;
    isExpress: boolean;
    direction: string;
    arrivalTime: number;
    destination: string | null;
    track: string | null;
  }>;
};

console.log(`Station: ${data.station.name} (${data.station.id}) — Lines: ${data.station.routes.join(", ")}`);
console.log(`Stale feeds: ${data.staleFeeds.length === 0 ? "none" : data.staleFeeds.join(", ")}`);
console.log(`Upcoming arrivals (${data.arrivals.length}):`);
for (const a of data.arrivals) {
  const mins = Math.max(0, Math.round((a.arrivalTime - data.fetchedAt) / 60));
  const badge = a.isExpress ? `<${a.route}>` : `(${a.route})`;
  console.log(
    `  ${badge.padEnd(4)} [${a.direction}] ${String(mins).padStart(2)} min -> ${a.destination ?? "Unknown"}${a.track ? ` (Track ${a.track})` : ""}`
  );
}
