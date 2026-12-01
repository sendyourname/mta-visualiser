export type GtfsFeedSlug =
  | "gtfs"
  | "gtfs-ace"
  | "gtfs-bdfm"
  | "gtfs-g"
  | "gtfs-jz"
  | "gtfs-l"
  | "gtfs-nqrw"
  | "gtfs-si";

export type DirectionCode = "N" | "S";
export type DirectionFilter = "N" | "S" | "both";

export interface Station {
  id: string;
  name: string;
  borough: string;
  stopIds: string[];
  routes: string[];
  feeds: GtfsFeedSlug[];
  northLabel: string;
  southLabel: string;
  lat: number;
  lon: number;
}

export interface StationCatalog {
  generatedAt: string;
  source: string;
  count: number;
  stations: Station[];
}

export interface Arrival {
  tripId: string;
  /** Normalized display line, e.g. "6", "F", "S", "A" */
  route: string;
  /** Raw GTFS route_id, e.g. "6X", "FX", "GS", "A" */
  rawRoute: string;
  /** True for diamond/express variants like 6X, 7X, FX */
  isExpress: boolean;
  /** "N" (Uptown / Northbound) or "S" (Downtown / Southbound) */
  direction: DirectionCode;
  /** Directed GTFS stop_id, e.g. "635N" */
  stopId: string;
  /** Unix epoch seconds */
  arrivalTime: number;
  /** Terminal station name inferred from the final stop of the trip */
  destination: string | null;
  /** Scheduled or actual track when provided by NYCT extension */
  track: string | null;
  /** Whether a physical train has been assigned in NYCT extension */
  isAssigned: boolean | null;
}

export interface StationArrivalsResponse {
  station: {
    id: string;
    name: string;
    borough: string;
    routes: string[];
    northLabel: string;
    southLabel: string;
  };
  fetchedAt: number;
  feedTimestamps: Record<string, number>;
  staleFeeds: string[];
  arrivals: Arrival[];
}
