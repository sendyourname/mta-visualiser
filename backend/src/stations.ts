import rawCatalog from "./data/stations.json" with { type: "json" };
import type { Station, StationCatalog } from "../types.ts";

const catalog = rawCatalog as StationCatalog;

const byId = new Map<string, Station>();
const byStopId = new Map<string, Station>();

for (const station of catalog.stations) {
  byId.set(station.id, station);
  for (const stopId of station.stopIds) {
    byStopId.set(stopId.toUpperCase(), station);
  }
}

export function getAllStations(): Station[] {
  return catalog.stations;
}

/**
 * Resolves a station by its canonical id (e.g. "mta-602") OR any GTFS parent stop_id (e.g. "635", "R20").
 */
export function findStation(idOrStopId: string): Station | undefined {
  const trimmed = idOrStopId.trim();
  if (!trimmed) return undefined;
  return (
    byId.get(trimmed) ??
    byStopId.get(trimmed.toUpperCase()) ??
    byId.get(`mta-${trimmed}`)
  );
}

/**
 * Looks up a human-readable terminal name from a directed or parent GTFS stop_id (e.g. "601N" -> "Pelham Bay Park").
 */
export function resolveStopName(stopId: string): string | null {
  if (!stopId) return null;
  const upper = stopId.toUpperCase();
  const parent =
    upper.endsWith("N") || upper.endsWith("S") ? upper.slice(0, -1) : upper;
  const station = byStopId.get(parent);
  if (!station) return null;
  // For multi-name complexes, use the first (shortest) station name as terminal label
  return station.name.split(" / ")[0] ?? station.name;
}

export function searchStations(query?: string, route?: string): Station[] {
  const q = query?.trim().toLowerCase() ?? "";
  const r = route?.trim().toUpperCase() ?? "";

  return catalog.stations.filter((station) => {
    if (r && !station.routes.includes(r)) {
      return false;
    }
    if (!q) return true;
    return (
      station.name.toLowerCase().includes(q) ||
      station.borough.toLowerCase().includes(q) ||
      station.id === q ||
      station.stopIds.some((s) => s.toLowerCase() === q) ||
      station.routes.some((rt) => rt.toLowerCase() === q)
    );
  });
}
