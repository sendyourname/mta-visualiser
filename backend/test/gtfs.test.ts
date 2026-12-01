import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { decodeGtfsFeedMessage } from "../src/gtfs/protobuf.ts";
import { extractStationArrivals, normalizeRoute } from "../src/gtfs/mta.ts";
import { handleRequest } from "../src/handler.ts";
import { findStation, searchStations } from "../src/stations.ts";

// --- Tiny Protobuf wire encoder helpers for deterministic test fixtures ---
function encodeVarint(value: number | bigint): Uint8Array {
  let v = typeof value === "bigint" ? value : BigInt(value);
  const out: number[] = [];
  while (v > 0x7fn) {
    out.push(Number((v & 0x7fn) | 0x80n));
    v >>= 7n;
  }
  out.push(Number(v));
  return Uint8Array.from(out);
}

function concatBytes(...chunks: Uint8Array[]): Uint8Array {
  const total = chunks.reduce((sum, c) => sum + c.byteLength, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.byteLength;
  }
  return out;
}

function tagVarint(field: number, value: number | bigint): Uint8Array {
  return concatBytes(encodeVarint((field << 3) | 0), encodeVarint(value));
}

function tagBytes(field: number, payload: Uint8Array): Uint8Array {
  return concatBytes(
    encodeVarint((field << 3) | 2),
    encodeVarint(payload.byteLength),
    payload
  );
}

function tagString(field: number, str: string): Uint8Array {
  return tagBytes(field, new TextEncoder().encode(str));
}

function buildSampleGtfsFeed(baseNow: number): Uint8Array {
  const header = concatBytes(
    tagString(1, "2.0"),
    tagVarint(3, baseNow)
  );

  // Trip 1: Northbound 6X express arriving at 14 St-Union Sq (635N) in 3m, ending at Pelham Bay Park (601N)
  const nyctTrip1 = concatBytes(tagString(1, "06 1200+ BBR/PBP"), tagVarint(2, 1), tagVarint(3, 1));
  const tripDesc1 = concatBytes(
    tagString(1, "trip-6x-north"),
    tagString(5, "6X"),
    tagBytes(1001, nyctTrip1)
  );
  const nyctStu1 = concatBytes(tagString(1, "4"), tagString(2, "4A"));
  const stu1a = concatBytes(
    tagBytes(2, tagVarint(2, baseNow + 180)),
    tagString(4, "635N"),
    tagBytes(1001, nyctStu1)
  );
  const stu1b = concatBytes(
    tagBytes(2, tagVarint(2, baseNow + 1800)),
    tagString(4, "601N")
  );
  const entity1 = concatBytes(
    tagString(1, "ent-1"),
    tagBytes(3, concatBytes(tagBytes(1, tripDesc1), tagBytes(2, stu1a), tagBytes(2, stu1b)))
  );

  // Trip 2: Southbound 4 train arriving at 14 St-Union Sq (635S) in 1m, ending at Crown Hts-Utica Av (250S)
  const tripDesc2 = concatBytes(tagString(1, "trip-4-south"), tagString(5, "4"));
  const stu2a = concatBytes(
    tagBytes(2, tagVarint(2, baseNow + 60)),
    tagString(4, "635S")
  );
  const stu2b = concatBytes(
    tagBytes(2, tagVarint(2, baseNow + 1400)),
    tagString(4, "250S")
  );
  const entity2 = concatBytes(
    tagString(1, "ent-2"),
    tagBytes(3, concatBytes(tagBytes(1, tripDesc2), tagBytes(2, stu2a), tagBytes(2, stu2b)))
  );

  // Trip 3: Skipped stop + past train (should be excluded)
  const tripDesc3 = concatBytes(tagString(1, "trip-5-skipped"), tagString(5, "5"));
  const stu3Skipped = concatBytes(
    tagBytes(2, tagVarint(2, baseNow + 240)),
    tagString(4, "635N"),
    tagVarint(5, 1) // SKIPPED
  );
  const entity3 = concatBytes(
    tagString(1, "ent-3"),
    tagBytes(3, concatBytes(tagBytes(1, tripDesc3), tagBytes(2, stu3Skipped)))
  );

  return concatBytes(
    tagBytes(1, header),
    tagBytes(2, entity1),
    tagBytes(2, entity2),
    tagBytes(2, entity3)
  );
}

describe("GTFS-RT Protobuf decoder & arrival extraction", () => {
  it("normalizes express and shuttle routes", () => {
    assert.deepEqual(normalizeRoute("6X"), { route: "6", isExpress: true });
    assert.deepEqual(normalizeRoute("FX"), { route: "F", isExpress: true });
    assert.deepEqual(normalizeRoute("GS"), { route: "S", isExpress: false });
    assert.deepEqual(normalizeRoute("FS"), { route: "S", isExpress: false });
    assert.deepEqual(normalizeRoute("A"), { route: "A", isExpress: false });
  });

  it("decodes binary GTFS-RT messages including NYCT extensions", () => {
    const now = 1764620000;
    const raw = buildSampleGtfsFeed(now);
    const decoded = decodeGtfsFeedMessage(raw);

    assert.equal(decoded.timestamp, now);
    assert.equal(decoded.tripUpdates.length, 3);
    assert.equal(decoded.tripUpdates[0]!.routeId, "6X");
    assert.equal(decoded.tripUpdates[0]!.nyct?.isAssigned, true);
    assert.equal(decoded.tripUpdates[0]!.stopTimeUpdates[0]!.actualTrack, "4A");
  });

  it("extracts arrivals for a complex, filters direction/lines, and resolves terminals", () => {
    const now = 1764620000;
    const unionSq = findStation("635"); // 14 St-Union Sq complex
    assert.ok(unionSq, "Expected 14 St-Union Sq to exist in catalog");
    assert.ok(unionSq.routes.includes("4"));
    assert.ok(unionSq.routes.includes("6"));
    assert.ok(unionSq.routes.includes("L"));

    const decoded = decodeGtfsFeedMessage(buildSampleGtfsFeed(now));

    const both = extractStationArrivals({
      station: unionSq,
      feeds: [{ slug: "gtfs", message: decoded }],
      direction: "both",
      nowSeconds: now,
      windowMinutes: 60,
      limit: 10,
    });
    assert.equal(both.length, 2);
    assert.equal(both[0]!.route, "4");
    assert.equal(both[0]!.direction, "S");
    assert.equal(both[1]!.route, "6");
    assert.equal(both[1]!.isExpress, true);
    assert.equal(both[1]!.direction, "N");
    assert.equal(both[1]!.track, "4A");
    assert.equal(both[1]!.destination, "Pelham Bay Park");

    const north6Only = extractStationArrivals({
      station: unionSq,
      feeds: [{ slug: "gtfs", message: decoded }],
      direction: "N",
      lines: ["6"],
      nowSeconds: now,
      windowMinutes: 60,
      limit: 10,
    });
    assert.equal(north6Only.length, 1);
    assert.equal(north6Only[0]!.rawRoute, "6X");
  });
});

describe("HTTP handler", () => {
  it("serves health and station search", async () => {
    const health = await handleRequest(new Request("https://api.test/health"));
    assert.equal(health.status, 200);
    const healthJson = (await health.json()) as { ok: boolean; stations: number };
    assert.equal(healthJson.ok, true);
    assert.ok(healthJson.stations > 400);

    const search = await handleRequest(
      new Request("https://api.test/api/stations?q=union%20sq")
    );
    assert.equal(search.status, 200);
    const searchJson = (await search.json()) as { count: number };
    assert.ok(searchJson.count >= 1);
  });

  it("serves /api/arrivals with mocked GTFS-RT feed", async () => {
    const now = Math.floor(Date.now() / 1000);
    const feedBytes = buildSampleGtfsFeed(now);
    const unionSq = searchStations("union sq")[0]!;

    const mockFetch: typeof fetch = async () =>
      new Response(feedBytes, {
        status: 200,
        headers: { "Content-Type": "application/x-protobuf" },
      });

    const res = await handleRequest(
      new Request(
        `https://api.test/api/arrivals?station=${unionSq.id}&direction=N&lines=6&fresh=1`
      ),
      { fetchImpl: mockFetch }
    );
    assert.equal(res.status, 200);
    const json = (await res.json()) as {
      station: { name: string };
      arrivals: Array<{ route: string; isExpress: boolean; destination: string }>;
    };
    assert.equal(json.arrivals.length, 1);
    assert.equal(json.arrivals[0]!.route, "6");
    assert.equal(json.arrivals[0]!.isExpress, true);
    assert.equal(json.arrivals[0]!.destination, "Pelham Bay Park");
  });

  it("returns 400 and 404 on invalid queries", async () => {
    const missing = await handleRequest(new Request("https://api.test/api/arrivals"));
    assert.equal(missing.status, 400);

    const unknown = await handleRequest(
      new Request("https://api.test/api/arrivals?station=DOES_NOT_EXIST")
    );
    assert.equal(unknown.status, 404);
  });
});
