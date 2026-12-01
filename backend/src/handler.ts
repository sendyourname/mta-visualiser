import { getStationArrivals } from "./gtfs/mta.ts";
import { findStation, getAllStations, searchStations } from "./stations.ts";
import type { DirectionFilter } from "./types.ts";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

function jsonResponse(
  body: unknown,
  status = 200,
  extraHeaders: Record<string, string> = {}
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...CORS_HEADERS,
      ...extraHeaders,
    },
  });
}

function parseDirection(raw: string | null): DirectionFilter {
  const lower = (raw ?? "both").trim().toLowerCase();
  if (lower === "n" || lower === "north" || lower === "uptown") return "N";
  if (lower === "s" || lower === "south" || lower === "downtown") return "S";
  return "both";
}

function parseBoundedInt(
  raw: string | null,
  fallback: number,
  min: number,
  max: number
): number {
  if (!raw) return fallback;
  const parsed = Number.parseInt(raw, 10);
  if (!Number.isFinite(parsed)) return fallback;
  return Math.max(min, Math.min(max, parsed));
}

export async function handleRequest(
  request: Request,
  options: { fetchImpl?: typeof fetch } = {}
): Promise<Response> {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  if (request.method !== "GET") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const url = new URL(request.url);
  const path = url.pathname.replace(/\/+$/, "") || "/";

  if (path === "/" || path === "/health") {
    return jsonResponse({
      ok: true,
      service: "mta-visualiser-api",
      stations: getAllStations().length,
    });
  }

  if (path === "/api/stations") {
    const q = url.searchParams.get("q") ?? undefined;
    const route = url.searchParams.get("route") ?? undefined;
    const stations = searchStations(q, route);
    return jsonResponse(
      { count: stations.length, stations },
      200,
      { "Cache-Control": "public, max-age=86400" }
    );
  }

  if (path.startsWith("/api/stations/")) {
    const id = decodeURIComponent(path.slice("/api/stations/".length));
    const station = findStation(id);
    if (!station) {
      return jsonResponse({ error: `Station not found: ${id}` }, 404);
    }
    return jsonResponse(station, 200, {
      "Cache-Control": "public, max-age=86400",
    });
  }

  if (path === "/api/arrivals") {
    const stationParam = url.searchParams.get("station");
    if (!stationParam) {
      return jsonResponse(
        { error: "Missing required query parameter: station" },
        400
      );
    }

    const station = findStation(stationParam);
    if (!station) {
      return jsonResponse(
        { error: `Unknown station id or GTFS stopId: ${stationParam}` },
        404
      );
    }

    const direction = parseDirection(url.searchParams.get("direction"));
    const linesParam = url.searchParams.get("lines");
    const lines = linesParam
      ? linesParam
          .split(",")
          .map((s) => s.trim())
          .filter(Boolean)
      : undefined;
    const windowMinutes = parseBoundedInt(
      url.searchParams.get("window"),
      60,
      5,
      120
    );
    const limit = parseBoundedInt(url.searchParams.get("limit"), 24, 1, 60);
    const bypassCache = url.searchParams.get("fresh") === "1";

    try {
      const payload = await getStationArrivals({
        station,
        direction,
        lines,
        windowMinutes,
        limit,
        fetchImpl: options.fetchImpl,
        bypassCache,
      });

      return jsonResponse(payload, 200, {
        "Cache-Control": bypassCache ? "no-store" : "public, max-age=15",
      });
    } catch (err) {
      const message = err instanceof Error ? err.message : "Unknown error";
      return jsonResponse(
        { error: "Failed to fetch MTA arrivals", detail: message },
        502
      );
    }
  }

  return jsonResponse({ error: "Not found" }, 404);
}
