/**
 * Fetches official MTA Subway Stations metadata from NY Open Data (dataset 39hk-dx4f)
 * and builds a compact, complex-grouped stations.json shared by the backend API and iOS app.
 *
 * Usage: node scripts/build-stations.mjs
 */

import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(__dirname, "..");

const MTA_STATIONS_URL =
  "https://data.ny.gov/resource/39hk-dx4f.json?$limit=1000";

const BOROUGH_NAMES = {
  M: "Manhattan",
  Bk: "Brooklyn",
  Q: "Queens",
  Bx: "Bronx",
  SI: "Staten Island",
};

// Map each subway line to its official MTA GTFS-RT feed slug
export const ROUTE_TO_FEED = {
  "1": "gtfs",
  "2": "gtfs",
  "3": "gtfs",
  "4": "gtfs",
  "5": "gtfs",
  "6": "gtfs",
  "6X": "gtfs",
  "7": "gtfs",
  "7X": "gtfs",
  S: "gtfs",
  GS: "gtfs",
  A: "gtfs-ace",
  C: "gtfs-ace",
  E: "gtfs-ace",
  H: "gtfs-ace",
  FS: "gtfs-bdfm",
  B: "gtfs-bdfm",
  D: "gtfs-bdfm",
  F: "gtfs-bdfm",
  FX: "gtfs-bdfm",
  M: "gtfs-bdfm",
  G: "gtfs-g",
  J: "gtfs-jz",
  Z: "gtfs-jz",
  L: "gtfs-l",
  N: "gtfs-nqrw",
  Q: "gtfs-nqrw",
  R: "gtfs-nqrw",
  W: "gtfs-nqrw",
  SIR: "gtfs-si",
  SI: "gtfs-si",
};

const ROUTE_ORDER = [
  "1", "2", "3", "4", "5", "6", "7",
  "A", "C", "E",
  "B", "D", "F", "M",
  "G",
  "J", "Z",
  "L",
  "N", "Q", "R", "W",
  "S", "FS", "H", "SIR",
];

function sortRoutes(routes) {
  return [...routes].sort((a, b) => {
    const ia = ROUTE_ORDER.indexOf(a);
    const ib = ROUTE_ORDER.indexOf(b);
    if (ia === -1 && ib === -1) return a.localeCompare(b);
    if (ia === -1) return 1;
    if (ib === -1) return -1;
    return ia - ib;
  });
}

function feedForRouteAndStop(route, gtfsStopId) {
  if (route === "S") {
    if (/^S0[1-5]$/.test(gtfsStopId)) return "gtfs-bdfm"; // Franklin Ave Shuttle (FS)
    if (gtfsStopId.startsWith("H")) return "gtfs-ace";    // Rockaway Park Shuttle (H)
    if (gtfsStopId === "901" || gtfsStopId === "902") return "gtfs"; // 42 St Shuttle (GS)
  }
  return ROUTE_TO_FEED[route];
}

function cleanLabel(label, fallback) {
  if (!label || typeof label !== "string") return fallback;
  const trimmed = label.trim();
  return trimmed.length > 0 ? trimmed : fallback;
}

async function main() {
  console.log(`Fetching MTA Subway Stations from ${MTA_STATIONS_URL}...`);
  const res = await fetch(MTA_STATIONS_URL, {
    headers: { Accept: "application/json" },
  });
  if (!res.ok) {
    throw new Error(`Failed to fetch MTA stations: HTTP ${res.status}`);
  }
  const rows = await res.json();
  console.log(`Received ${rows.length} platform/station rows.`);

  // Group by complex_id so transfer complexes (e.g., 14 St - Union Sq, Times Sq-42 St)
  // appear as a single selectable station with all GTFS stop_ids & lines combined.
  const complexes = new Map();

  for (const row of rows) {
    const gtfsStopId = (row.gtfs_stop_id || "").trim();
    const complexId = (row.complex_id || gtfsStopId).trim();
    const stopName = (row.stop_name || "").trim();
    if (!gtfsStopId || !stopName) continue;

    const boroughCode = (row.borough || "").trim();
    const borough = BOROUGH_NAMES[boroughCode] || boroughCode || "NYC";
    const routesRaw = (row.daytime_routes || "")
      .split(/\s+/)
      .map((r) => r.trim())
      .filter(Boolean);

    const northLabel = cleanLabel(row.north_direction_label, "Uptown / Northbound");
    const southLabel = cleanLabel(row.south_direction_label, "Downtown / Southbound");
    const lat = Number.parseFloat(row.gtfs_latitude);
    const lon = Number.parseFloat(row.gtfs_longitude);

    let entry = complexes.get(complexId);
    if (!entry) {
      entry = {
        id: complexId,
        names: new Set(),
        borough,
        stopIds: new Set(),
        routes: new Set(),
        feeds: new Set(),
        stopRoutes: {},
        northLabels: new Set(),
        southLabels: new Set(),
        latSum: 0,
        lonSum: 0,
        coordCount: 0,
      };
      complexes.set(complexId, entry);
    }

    entry.names.add(stopName);
    entry.stopIds.add(gtfsStopId);
    for (const r of routesRaw) {
      entry.routes.add(r);
      const feed = feedForRouteAndStop(r, gtfsStopId);
      if (feed) entry.feeds.add(feed);
    }
    entry.stopRoutes[gtfsStopId] = sortRoutes(new Set(routesRaw));
    if (row.north_direction_label?.trim()) entry.northLabels.add(northLabel);
    if (row.south_direction_label?.trim()) entry.southLabels.add(southLabel);
    if (Number.isFinite(lat) && Number.isFinite(lon)) {
      entry.latSum += lat;
      entry.lonSum += lon;
      entry.coordCount += 1;
    }
  }

  const stations = [];
  for (const entry of complexes.values()) {
    const uniqueNames = [...entry.names];
    // Combine distinct names in a complex (e.g., "Times Sq-42 St / 42 St-Port Authority Bus Terminal")
    const name =
      uniqueNames.length === 1
        ? uniqueNames[0]
        : uniqueNames.sort((a, b) => a.length - b.length).join(" / ");

    const routes = sortRoutes(entry.routes);
    const feeds = [...entry.feeds].sort();

    const northLabel =
      [...entry.northLabels][0] || "Uptown";
    const southLabel =
      [...entry.southLabels][0] || "Downtown";

    stations.push({
      id: `mta-${entry.id}`,
      name,
      borough: entry.borough,
      stopIds: [...entry.stopIds].sort(),
      routes,
      feeds,
      northLabel,
      southLabel,
      lat:
        entry.coordCount > 0
          ? Number((entry.latSum / entry.coordCount).toFixed(5))
          : 0,
      lon:
        entry.coordCount > 0
          ? Number((entry.lonSum / entry.coordCount).toFixed(5))
          : 0,
    });
  }

  // Sort alphabetically by name, then borough
  stations.sort((a, b) =>
    a.name.localeCompare(b.name) || a.borough.localeCompare(b.borough)
  );

  const payload = {
    generatedAt: new Date().toISOString(),
    source: "NY Open Data MTA Subway Stations (39hk-dx4f)",
    count: stations.length,
    stations,
  };

  const outputs = [
    resolve(ROOT, "backend/src/data/stations.json"),
    resolve(ROOT, "ios/Shared/Resources/stations.json"),
  ];

  for (const outPath of outputs) {
    mkdirSync(dirname(outPath), { recursive: true });
    writeFileSync(outPath, JSON.stringify(payload, null, 2) + "\n", "utf8");
    console.log(`Wrote ${stations.length} stations to ${outPath}`);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
