import { decodeGtfsFeedMessage, type GtfsFeedMessage } from "./protobuf.ts";
import { resolveStopName } from "../stations.ts";
import type {
  Arrival,
  DirectionCode,
  DirectionFilter,
  GtfsFeedSlug,
  Station,
  StationArrivalsResponse,
} from "../types.ts";

export const MTA_FEED_URLS: Record<GtfsFeedSlug, string> = {
  gtfs: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs",
  "gtfs-ace": "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-ace",
  "gtfs-bdfm": "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-bdfm",
  "gtfs-g": "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-g",
  "gtfs-jz": "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-jz",
  "gtfs-l": "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-l",
  "gtfs-nqrw": "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-nqrw",
  "gtfs-si": "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-si",
};

const FEED_CACHE_TTL_SECONDS = 15;

interface CachedFeed {
  expiresAtMs: number;
  message: GtfsFeedMessage;
}

const memoryFeedCache = new Map<GtfsFeedSlug, CachedFeed>();

export function normalizeRoute(rawRoute: string): { route: string; isExpress: boolean } {
  const upper = rawRoute.trim().toUpperCase();
  if (upper === "6X" || upper === "7X" || upper === "FX" || upper === "5X") {
    return { route: upper.slice(0, -1), isExpress: true };
  }
  if (upper === "GS" || upper === "FS" || upper === "H") {
    return { route: "S", isExpress: false };
  }
  if (upper === "SI" || upper === "SIR") {
    return { route: "SIR", isExpress: false };
  }
  return { route: upper, isExpress: false };
}

export function extractDirectionFromStopId(stopId: string): DirectionCode | null {
  if (!stopId) return null;
  const last = stopId[stopId.length - 1]?.toUpperCase();
  if (last === "N") return "N";
  if (last === "S") return "S";
  return null;
}

export interface FetchFeedOptions {
  fetchImpl?: typeof fetch;
  nowMs?: number;
  bypassCache?: boolean;
}

export async function fetchDecodedFeed(
  slug: GtfsFeedSlug,
  options: FetchFeedOptions = {}
): Promise<GtfsFeedMessage> {
  const nowMs = options.nowMs ?? Date.now();
  if (!options.bypassCache) {
    const cached = memoryFeedCache.get(slug);
    if (cached && cached.expiresAtMs > nowMs) {
      return cached.message;
    }
  }

  const url = MTA_FEED_URLS[slug];
  const fetchFn = options.fetchImpl ?? fetch;

  // Use Cloudflare Workers Cache API when available; graceful fallback in Node.
  const cfCache =
    typeof caches !== "undefined" && "default" in caches
      ? (caches as unknown as { default: Cache }).default
      : undefined;

  let bytes: Uint8Array | null = null;
  if (cfCache && !options.bypassCache) {
    const cacheKey = new Request(url, { method: "GET" });
    const hit = await cfCache.match(cacheKey);
    if (hit) {
      bytes = new Uint8Array(await hit.arrayBuffer());
    }
  }

  if (!bytes) {
    const response = await fetchFn(url, {
      headers: {
        "User-Agent": "mta-visualiser-widget/1.0",
      },
    });
    if (!response.ok) {
      throw new Error(`MTA feed ${slug} returned HTTP ${response.status}`);
    }
    const buf = await response.arrayBuffer();
    bytes = new Uint8Array(buf);

    if (cfCache) {
      const cacheKey = new Request(url, { method: "GET" });
      const cacheResp = new Response(buf, {
        headers: {
          "Content-Type": "application/x-protobuf",
          "Cache-Control": `public, max-age=${FEED_CACHE_TTL_SECONDS}`,
        },
      });
      await cfCache.put(cacheKey, cacheResp);
    }
  }

  const decoded = decodeGtfsFeedMessage(bytes);
  memoryFeedCache.set(slug, {
    expiresAtMs: nowMs + FEED_CACHE_TTL_SECONDS * 1000,
    message: decoded,
  });
  return decoded;
}

export interface ExtractArrivalsParams {
  station: Station;
  feeds: Array<{ slug: GtfsFeedSlug; message: GtfsFeedMessage }>;
  direction: DirectionFilter;
  lines?: string[];
  nowSeconds: number;
  windowMinutes: number;
  limit: number;
}

/**
 * Pure extraction & filtering function — easily unit-tested without network access.
 */
export function extractStationArrivals(params: ExtractArrivalsParams): Arrival[] {
  const {
    station,
    feeds,
    direction,
    lines,
    nowSeconds,
    windowMinutes,
    limit,
  } = params;

  const targetStopIds = new Set<string>();
  for (const parentId of station.stopIds) {
    const upper = parentId.toUpperCase();
    if (direction === "N" || direction === "both") {
      targetStopIds.add(`${upper}N`);
    }
    if (direction === "S" || direction === "both") {
      targetStopIds.add(`${upper}S`);
    }
  }

  const lineFilter =
    lines && lines.length > 0
      ? new Set(lines.map((l) => normalizeRoute(l).route))
      : null;

  // Include trains up to 30s past scheduled arrival (just pulling into station)
  const minTime = nowSeconds - 30;
  const maxTime = nowSeconds + windowMinutes * 60;

  const dedup = new Map<string, Arrival>();

  for (const { message } of feeds) {
    for (const trip of message.tripUpdates) {
      if (!trip.routeId || trip.stopTimeUpdates.length === 0) continue;

      const { route, isExpress } = normalizeRoute(trip.routeId);
      if (lineFilter && !lineFilter.has(route)) continue;

      // Determine final stop for terminal destination name
      const lastStop = trip.stopTimeUpdates[trip.stopTimeUpdates.length - 1];
      const destination = lastStop ? resolveStopName(lastStop.stopId) : null;

      for (const stu of trip.stopTimeUpdates) {
        // ScheduleRelationship 1 = SKIPPED, 2 = NO_DATA
        if (stu.scheduleRelationship === 1 || stu.scheduleRelationship === 2) {
          continue;
        }
        const stopUpper = stu.stopId.toUpperCase();
        if (!targetStopIds.has(stopUpper)) continue;

        const dir = extractDirectionFromStopId(stopUpper);
        if (!dir) continue;

        const arrivalTime = stu.arrivalTime ?? stu.departureTime;
        if (!arrivalTime || arrivalTime < minTime || arrivalTime > maxTime) {
          continue;
        }

        const key = `${trip.tripId}:${stopUpper}`;
        const existing = dedup.get(key);
        if (!existing || arrivalTime < existing.arrivalTime) {
          dedup.set(key, {
            tripId: trip.tripId,
            route,
            rawRoute: trip.routeId,
            isExpress,
            direction: dir,
            stopId: stopUpper,
            arrivalTime,
            destination,
            track: stu.actualTrack ?? stu.scheduledTrack ?? null,
            isAssigned: trip.nyct?.isAssigned ?? null,
          });
        }
      }
    }
  }

  const sorted = [...dedup.values()].sort((a, b) => a.arrivalTime - b.arrivalTime);
  return sorted.slice(0, limit);
}

export async function getStationArrivals(params: {
  station: Station;
  direction: DirectionFilter;
  lines?: string[];
  windowMinutes: number;
  limit: number;
  fetchImpl?: typeof fetch;
  bypassCache?: boolean;
}): Promise<StationArrivalsResponse> {
  const { station, direction, lines, windowMinutes, limit, fetchImpl, bypassCache } =
    params;

  // Narrow feeds to only those needed for requested lines if specified
  const feedsToFetch = selectFeedsForStation(station, lines);
  const nowMs = Date.now();
  const nowSeconds = Math.floor(nowMs / 1000);

  const feedTimestamps: Record<string, number> = {};
  const staleFeeds: string[] = [];
  const decodedFeeds: Array<{ slug: GtfsFeedSlug; message: GtfsFeedMessage }> = [];

  const results = await Promise.allSettled(
    feedsToFetch.map(async (slug) => ({
      slug,
      message: await fetchDecodedFeed(slug, { fetchImpl, nowMs, bypassCache }),
    }))
  );

  for (let i = 0; i < results.length; i++) {
    const slug = feedsToFetch[i]!;
    const res = results[i]!;
    if (res.status === "fulfilled") {
      decodedFeeds.push(res.value);
      feedTimestamps[slug] = res.value.message.timestamp;
    } else {
      staleFeeds.push(slug);
    }
  }

  const arrivals = extractStationArrivals({
    station,
    feeds: decodedFeeds,
    direction,
    lines,
    nowSeconds,
    windowMinutes,
    limit,
  });

  return {
    station: {
      id: station.id,
      name: station.name,
      borough: station.borough,
      routes: station.routes,
      northLabel: station.northLabel,
      southLabel: station.southLabel,
    },
    fetchedAt: nowSeconds,
    feedTimestamps,
    staleFeeds,
    arrivals,
  };
}

const ROUTE_FEED_MAP: Record<string, GtfsFeedSlug[]> = {
  "1": ["gtfs"],
  "2": ["gtfs"],
  "3": ["gtfs"],
  "4": ["gtfs"],
  "5": ["gtfs"],
  "6": ["gtfs"],
  "7": ["gtfs"],
  A: ["gtfs-ace"],
  C: ["gtfs-ace"],
  E: ["gtfs-ace"],
  B: ["gtfs-bdfm"],
  D: ["gtfs-bdfm"],
  F: ["gtfs-bdfm"],
  M: ["gtfs-bdfm"],
  G: ["gtfs-g"],
  J: ["gtfs-jz"],
  Z: ["gtfs-jz"],
  L: ["gtfs-l"],
  N: ["gtfs-nqrw"],
  Q: ["gtfs-nqrw"],
  R: ["gtfs-nqrw"],
  W: ["gtfs-nqrw"],
  S: ["gtfs", "gtfs-ace", "gtfs-bdfm"],
  SIR: ["gtfs-si"],
};

function selectFeedsForStation(
  station: Station,
  lines?: string[]
): GtfsFeedSlug[] {
  if (!lines || lines.length === 0) {
    return station.feeds;
  }
  const stationFeedSet = new Set(station.feeds);
  const selected = new Set<GtfsFeedSlug>();
  for (const raw of lines) {
    const { route } = normalizeRoute(raw);
    const candidates = ROUTE_FEED_MAP[route] ?? [];
    for (const feed of candidates) {
      if (stationFeedSet.has(feed)) {
        selected.add(feed);
      }
    }
  }
  return selected.size > 0 ? [...selected] : station.feeds;
}
