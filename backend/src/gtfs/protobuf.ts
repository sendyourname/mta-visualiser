/**
 * Zero-dependency binary Protobuf wire decoder tailored for MTA GTFS-Realtime
 * (gtfs-realtime.proto + nyct-subway.proto extensions).
 *
 * Works identically in Cloudflare Workers, Node.js, and browsers without eval/new Function.
 */

export interface GtfsFeedMessage {
  timestamp: number;
  tripUpdates: GtfsTripUpdate[];
}

export interface GtfsTripUpdate {
  entityId: string;
  tripId: string;
  routeId: string;
  startDate?: string;
  nyct?: {
    trainId?: string;
    isAssigned?: boolean;
    direction?: number;
  };
  stopTimeUpdates: GtfsStopTimeUpdate[];
}

export interface GtfsStopTimeUpdate {
  stopId: string;
  stopSequence?: number;
  arrivalTime?: number;
  departureTime?: number;
  scheduleRelationship?: number;
  scheduledTrack?: string;
  actualTrack?: string;
}

const textDecoder = new TextDecoder("utf-8");

class ProtoReader {
  readonly buf: Uint8Array;
  pos: number;
  readonly end: number;

  constructor(buf: Uint8Array, start = 0, end = buf.byteLength) {
    this.buf = buf;
    this.pos = start;
    this.end = end;
  }

  hasMore(): boolean {
    return this.pos < this.end;
  }

  readVarintBigInt(): bigint {
    let result = 0n;
    let shift = 0n;
    while (this.pos < this.end) {
      const byte = this.buf[this.pos++];
      result |= BigInt(byte & 0x7f) << shift;
      if ((byte & 0x80) === 0) {
        return result;
      }
      shift += 7n;
      if (shift > 70n) {
        throw new Error("Protobuf varint overflow");
      }
    }
    throw new Error("Unexpected EOF while reading varint");
  }

  readUint32(): number {
    return Number(BigInt.asUintN(32, this.readVarintBigInt()));
  }

  readInt64(): number {
    return Number(BigInt.asIntN(64, this.readVarintBigInt()));
  }

  readUint64(): number {
    return Number(BigInt.asUintN(64, this.readVarintBigInt()));
  }

  readBool(): boolean {
    return this.readVarintBigInt() !== 0n;
  }

  readLengthDelimitedRange(): [number, number] {
    const length = this.readUint32();
    const start = this.pos;
    const end = start + length;
    if (end > this.end) {
      throw new Error("Protobuf length-delimited field exceeds message bounds");
    }
    this.pos = end;
    return [start, end];
  }

  readString(): string {
    const [start, end] = this.readLengthDelimitedRange();
    return textDecoder.decode(this.buf.subarray(start, end));
  }

  skipField(wireType: number): void {
    switch (wireType) {
      case 0:
        this.readVarintBigInt();
        return;
      case 1:
        this.pos += 8;
        if (this.pos > this.end) throw new Error("Unexpected EOF skipping 64-bit field");
        return;
      case 2: {
        const length = this.readUint32();
        this.pos += length;
        if (this.pos > this.end) throw new Error("Unexpected EOF skipping bytes field");
        return;
      }
      case 5:
        this.pos += 4;
        if (this.pos > this.end) throw new Error("Unexpected EOF skipping 32-bit field");
        return;
      default:
        throw new Error(`Unsupported Protobuf wire type: ${wireType}`);
    }
  }
}

function decodeFeedHeader(buf: Uint8Array, start: number, end: number): number {
  const reader = new ProtoReader(buf, start, end);
  let timestamp = 0;
  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 3 && wire === 0) {
      timestamp = reader.readUint64();
    } else {
      reader.skipField(wire);
    }
  }
  return timestamp;
}

function decodeStopTimeEvent(buf: Uint8Array, start: number, end: number): number | undefined {
  const reader = new ProtoReader(buf, start, end);
  let time: number | undefined;
  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 2 && wire === 0) {
      time = reader.readInt64();
    } else {
      reader.skipField(wire);
    }
  }
  return time;
}

function decodeNyctStopTimeUpdate(
  buf: Uint8Array,
  start: number,
  end: number
): { scheduledTrack?: string; actualTrack?: string } {
  const reader = new ProtoReader(buf, start, end);
  let scheduledTrack: string | undefined;
  let actualTrack: string | undefined;
  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 1 && wire === 2) {
      scheduledTrack = reader.readString();
    } else if (field === 2 && wire === 2) {
      actualTrack = reader.readString();
    } else {
      reader.skipField(wire);
    }
  }
  return { scheduledTrack, actualTrack };
}

function decodeStopTimeUpdate(
  buf: Uint8Array,
  start: number,
  end: number
): GtfsStopTimeUpdate {
  const reader = new ProtoReader(buf, start, end);
  const update: GtfsStopTimeUpdate = { stopId: "" };
  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 1 && wire === 0) {
      update.stopSequence = reader.readUint32();
    } else if (field === 2 && wire === 2) {
      const [s, e] = reader.readLengthDelimitedRange();
      update.arrivalTime = decodeStopTimeEvent(buf, s, e);
    } else if (field === 3 && wire === 2) {
      const [s, e] = reader.readLengthDelimitedRange();
      update.departureTime = decodeStopTimeEvent(buf, s, e);
    } else if (field === 4 && wire === 2) {
      update.stopId = reader.readString();
    } else if (field === 5 && wire === 0) {
      update.scheduleRelationship = reader.readUint32();
    } else if (field === 1001 && wire === 2) {
      const [s, e] = reader.readLengthDelimitedRange();
      const nyct = decodeNyctStopTimeUpdate(buf, s, e);
      update.scheduledTrack = nyct.scheduledTrack;
      update.actualTrack = nyct.actualTrack;
    } else {
      reader.skipField(wire);
    }
  }
  return update;
}

function decodeNyctTripDescriptor(
  buf: Uint8Array,
  start: number,
  end: number
): { trainId?: string; isAssigned?: boolean; direction?: number } {
  const reader = new ProtoReader(buf, start, end);
  let trainId: string | undefined;
  let isAssigned: boolean | undefined;
  let direction: number | undefined;
  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 1 && wire === 2) {
      trainId = reader.readString();
    } else if (field === 2 && wire === 0) {
      isAssigned = reader.readBool();
    } else if (field === 3 && wire === 0) {
      direction = reader.readUint32();
    } else {
      reader.skipField(wire);
    }
  }
  return { trainId, isAssigned, direction };
}

function decodeTripDescriptor(
  buf: Uint8Array,
  start: number,
  end: number
): {
  tripId: string;
  routeId: string;
  startDate?: string;
  nyct?: { trainId?: string; isAssigned?: boolean; direction?: number };
} {
  const reader = new ProtoReader(buf, start, end);
  let tripId = "";
  let routeId = "";
  let startDate: string | undefined;
  let nyct: { trainId?: string; isAssigned?: boolean; direction?: number } | undefined;

  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 1 && wire === 2) {
      tripId = reader.readString();
    } else if (field === 3 && wire === 2) {
      startDate = reader.readString();
    } else if (field === 5 && wire === 2) {
      routeId = reader.readString();
    } else if (field === 1001 && wire === 2) {
      const [s, e] = reader.readLengthDelimitedRange();
      nyct = decodeNyctTripDescriptor(buf, s, e);
    } else {
      reader.skipField(wire);
    }
  }
  return { tripId, routeId, startDate, nyct };
}

function decodeTripUpdate(
  entityId: string,
  buf: Uint8Array,
  start: number,
  end: number
): GtfsTripUpdate {
  const reader = new ProtoReader(buf, start, end);
  let tripId = "";
  let routeId = "";
  let startDate: string | undefined;
  let nyct: { trainId?: string; isAssigned?: boolean; direction?: number } | undefined;
  const stopTimeUpdates: GtfsStopTimeUpdate[] = [];

  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 1 && wire === 2) {
      const [s, e] = reader.readLengthDelimitedRange();
      const trip = decodeTripDescriptor(buf, s, e);
      tripId = trip.tripId;
      routeId = trip.routeId;
      startDate = trip.startDate;
      nyct = trip.nyct;
    } else if (field === 2 && wire === 2) {
      const [s, e] = reader.readLengthDelimitedRange();
      stopTimeUpdates.push(decodeStopTimeUpdate(buf, s, e));
    } else {
      reader.skipField(wire);
    }
  }

  return {
    entityId,
    tripId: tripId || entityId,
    routeId,
    startDate,
    nyct,
    stopTimeUpdates,
  };
}

function decodeFeedEntity(
  buf: Uint8Array,
  start: number,
  end: number
): GtfsTripUpdate | null {
  const reader = new ProtoReader(buf, start, end);
  let entityId = "";
  let isDeleted = false;
  let tripUpdateRange: [number, number] | null = null;

  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 1 && wire === 2) {
      entityId = reader.readString();
    } else if (field === 2 && wire === 0) {
      isDeleted = reader.readBool();
    } else if (field === 3 && wire === 2) {
      tripUpdateRange = reader.readLengthDelimitedRange();
    } else {
      reader.skipField(wire);
    }
  }

  if (isDeleted || !tripUpdateRange) return null;
  return decodeTripUpdate(entityId, buf, tripUpdateRange[0], tripUpdateRange[1]);
}

export function decodeGtfsFeedMessage(bytes: Uint8Array): GtfsFeedMessage {
  const reader = new ProtoReader(bytes, 0, bytes.byteLength);
  let timestamp = 0;
  const tripUpdates: GtfsTripUpdate[] = [];

  while (reader.hasMore()) {
    const tag = reader.readUint32();
    const field = tag >>> 3;
    const wire = tag & 0x07;
    if (field === 1 && wire === 2) {
      const [s, e] = reader.readLengthDelimitedRange();
      timestamp = decodeFeedHeader(bytes, s, e);
    } else if (field === 2 && wire === 2) {
      const [s, e] = reader.readLengthDelimitedRange();
      const tripUpdate = decodeFeedEntity(bytes, s, e);
      if (tripUpdate) {
        tripUpdates.push(tripUpdate);
      }
    } else {
      reader.skipField(wire);
    }
  }

  return { timestamp, tripUpdates };
}
