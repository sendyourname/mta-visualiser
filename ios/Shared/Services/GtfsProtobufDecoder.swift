import Foundation

/// Zero-dependency, streaming binary Protobuf wire decoder for NYC MTA GTFS-Realtime feeds
/// (`gtfs-realtime.proto` + `nyct-subway.proto` extensions).
///
/// Filters `StopTimeUpdate` entries on the fly against target station stop IDs to keep
/// peak memory well under WidgetKit's ~30 MB extension cap.
public enum GtfsProtobufDecoder {

    public struct DecodedFeed: Sendable {
        public let timestamp: TimeInterval
        public let arrivals: [Arrival]
    }

    public static let mtaFeedURLs: [String: URL] = [
        "gtfs": URL(string: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs")!,
        "gtfs-ace": URL(string: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-ace")!,
        "gtfs-bdfm": URL(string: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-bdfm")!,
        "gtfs-g": URL(string: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-g")!,
        "gtfs-jz": URL(string: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-jz")!,
        "gtfs-l": URL(string: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-l")!,
        "gtfs-nqrw": URL(string: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-nqrw")!,
        "gtfs-si": URL(string: "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-si")!,
    ]

    public static func normalizeRoute(_ raw: String) -> (route: String, isExpress: Bool) {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch upper {
        case "5X", "6X", "7X", "FX":
            return (String(upper.dropLast()), true)
        case "GS", "FS", "H":
            return ("S", false)
        case "SI", "SIR":
            return ("SIR", false)
        default:
            return (upper, false)
        }
    }

    /// Decodes a single raw GTFS-RT Protobuf payload and immediately extracts only arrivals
    /// matching `targetStopIds` within `[minTime, maxTime]`.
    public static func decodeArrivals(
        from data: Data,
        targetStopIds: Set<String>,
        lineFilter: Set<String>?,
        minTime: TimeInterval,
        maxTime: TimeInterval
    ) -> DecodedFeed {
        guard !data.isEmpty else {
            return DecodedFeed(timestamp: 0, arrivals: [])
        }

        return data.withUnsafeBytes { rawBuf in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            var reader = WireReader(bytes: bytes, start: 0, end: bytes.count)
            var feedTimestamp: TimeInterval = 0
            var arrivals: [Arrival] = []

            while reader.hasMore {
                guard let tag = reader.readVarint() else { break }
                let field = tag >> 3
                let wire = UInt8(tag & 0x07)

                if field == 1 && wire == 2 {
                    guard let range = reader.readLengthRange() else { break }
                    feedTimestamp = decodeFeedHeader(bytes: bytes, range: range)
                } else if field == 2 && wire == 2 {
                    guard let range = reader.readLengthRange() else { break }
                    decodeFeedEntity(
                        bytes: bytes,
                        range: range,
                        targetStopIds: targetStopIds,
                        lineFilter: lineFilter,
                        minTime: minTime,
                        maxTime: maxTime,
                        into: &arrivals
                    )
                } else {
                    if !reader.skipField(wireType: wire) { break }
                }
            }

            return DecodedFeed(timestamp: feedTimestamp, arrivals: arrivals)
        }
    }

    // MARK: - Private Message Decoders

    private struct WireReader {
        let bytes: UnsafeBufferPointer<UInt8>
        var pos: Int
        let end: Int

        init(bytes: UnsafeBufferPointer<UInt8>, start: Int, end: Int) {
            self.bytes = bytes
            self.pos = start
            self.end = end
        }

        var hasMore: Bool { pos < end }

        mutating func readVarint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while pos < end {
                let b = bytes[pos]
                pos += 1
                result |= UInt64(b & 0x7F) << shift
                if (b & 0x80) == 0 {
                    return result
                }
                shift += 7
                if shift >= 64 { return nil }
            }
            return nil
        }

        mutating func readLengthRange() -> Range<Int>? {
            guard let rawLen = readVarint() else { return nil }
            let len = Int(rawLen)
            let start = pos
            let finish = start + len
            guard len >= 0, finish <= end else { return nil }
            pos = finish
            return start..<finish
        }

        mutating func readString() -> String? {
            guard let range = readLengthRange() else { return nil }
            return String(decoding: UnsafeBufferPointer(rebasing: bytes[range]), as: UTF8.self)
        }

        mutating func skipField(wireType: UInt8) -> Bool {
            switch wireType {
            case 0:
                return readVarint() != nil
            case 1:
                guard pos + 8 <= end else { return false }
                pos += 8
                return true
            case 2:
                return readLengthRange() != nil
            case 5:
                guard pos + 4 <= end else { return false }
                pos += 4
                return true
            default:
                return false
            }
        }
    }

    private static func decodeFeedHeader(bytes: UnsafeBufferPointer<UInt8>, range: Range<Int>) -> TimeInterval {
        var r = WireReader(bytes: bytes, start: range.lowerBound, end: range.upperBound)
        var ts: TimeInterval = 0
        while r.hasMore {
            guard let tag = r.readVarint() else { break }
            let field = tag >> 3
            let wire = UInt8(tag & 0x07)
            if field == 3 && wire == 0 {
                if let val = r.readVarint() { ts = TimeInterval(val) }
            } else if !r.skipField(wireType: wire) {
                break
            }
        }
        return ts
    }

    private static func decodeFeedEntity(
        bytes: UnsafeBufferPointer<UInt8>,
        range: Range<Int>,
        targetStopIds: Set<String>,
        lineFilter: Set<String>?,
        minTime: TimeInterval,
        maxTime: TimeInterval,
        into arrivals: inout [Arrival]
    ) {
        var r = WireReader(bytes: bytes, start: range.lowerBound, end: range.upperBound)
        var entityId = ""
        var isDeleted = false
        var tripUpdateRange: Range<Int>?

        while r.hasMore {
            guard let tag = r.readVarint() else { break }
            let field = tag >> 3
            let wire = UInt8(tag & 0x07)
            if field == 1 && wire == 2 {
                entityId = r.readString() ?? ""
            } else if field == 2 && wire == 0 {
                isDeleted = (r.readVarint() ?? 0) != 0
            } else if field == 3 && wire == 2 {
                tripUpdateRange = r.readLengthRange()
            } else if !r.skipField(wireType: wire) {
                break
            }
        }

        guard !isDeleted, let tuRange = tripUpdateRange else { return }
        decodeTripUpdate(
            entityId: entityId,
            bytes: bytes,
            range: tuRange,
            targetStopIds: targetStopIds,
            lineFilter: lineFilter,
            minTime: minTime,
            maxTime: maxTime,
            into: &arrivals
        )
    }

    private struct MatchedStop {
        let stopId: String
        let direction: DirectionCode
        let arrivalTime: TimeInterval
        let track: String?
    }

    private static func decodeTripUpdate(
        entityId: String,
        bytes: UnsafeBufferPointer<UInt8>,
        range: Range<Int>,
        targetStopIds: Set<String>,
        lineFilter: Set<String>?,
        minTime: TimeInterval,
        maxTime: TimeInterval,
        into arrivals: inout [Arrival]
    ) {
        var r = WireReader(bytes: bytes, start: range.lowerBound, end: range.upperBound)
        var tripId = ""
        var rawRoute = ""
        var isAssigned: Bool?
        var lastStopId: String?
        var matchedStops: [MatchedStop] = []

        while r.hasMore {
            guard let tag = r.readVarint() else { break }
            let field = tag >> 3
            let wire = UInt8(tag & 0x07)

            if field == 1 && wire == 2 {
                guard let tdRange = r.readLengthRange() else { break }
                let td = decodeTripDescriptor(bytes: bytes, range: tdRange)
                tripId = td.tripId
                rawRoute = td.routeId
                isAssigned = td.isAssigned

                // Fast-path skip if this trip's line isn't requested
                if let lineFilter, !rawRoute.isEmpty {
                    let norm = normalizeRoute(rawRoute).route
                    if !lineFilter.contains(norm) {
                        return
                    }
                }
            } else if field == 2 && wire == 2 {
                guard let stuRange = r.readLengthRange() else { break }
                let stu = decodeStopTimeUpdate(bytes: bytes, range: stuRange)
                if !stu.stopId.isEmpty {
                    lastStopId = stu.stopId
                }
                // ScheduleRelationship 1 = SKIPPED, 2 = NO_DATA
                guard stu.scheduleRelationship != 1, stu.scheduleRelationship != 2 else {
                    continue
                }
                let stopUpper = stu.stopId.uppercased()
                guard targetStopIds.contains(stopUpper) else { continue }
                guard let time = stu.arrivalTime ?? stu.departureTime,
                      time >= minTime, time <= maxTime else { continue }
                guard let dir = directionCode(from: stopUpper) else { continue }

                matchedStops.append(
                    MatchedStop(
                        stopId: stopUpper,
                        direction: dir,
                        arrivalTime: time,
                        track: stu.actualTrack ?? stu.scheduledTrack
                    )
                )
            } else if !r.skipField(wireType: wire) {
                break
            }
        }

        guard !matchedStops.isEmpty, !rawRoute.isEmpty else { return }
        let normalized = normalizeRoute(rawRoute)
        if let lineFilter, !lineFilter.contains(normalized.route) { return }

        let destination = lastStopId.flatMap { StationCatalog.shared.resolveStopName($0) }
        let finalTripId = tripId.isEmpty ? entityId : tripId

        for match in matchedStops {
            arrivals.append(
                Arrival(
                    tripId: finalTripId,
                    route: normalized.route,
                    rawRoute: rawRoute,
                    isExpress: normalized.isExpress,
                    direction: match.direction,
                    stopId: match.stopId,
                    arrivalTime: match.arrivalTime,
                    destination: destination,
                    track: match.track,
                    isAssigned: isAssigned
                )
            )
        }
    }

    private static func decodeTripDescriptor(
        bytes: UnsafeBufferPointer<UInt8>,
        range: Range<Int>
    ) -> (tripId: String, routeId: String, isAssigned: Bool?) {
        var r = WireReader(bytes: bytes, start: range.lowerBound, end: range.upperBound)
        var tripId = ""
        var routeId = ""
        var isAssigned: Bool?

        while r.hasMore {
            guard let tag = r.readVarint() else { break }
            let field = tag >> 3
            let wire = UInt8(tag & 0x07)
            if field == 1 && wire == 2 {
                tripId = r.readString() ?? ""
            } else if field == 5 && wire == 2 {
                routeId = r.readString() ?? ""
            } else if field == 1001 && wire == 2 {
                if let nyctRange = r.readLengthRange() {
                    isAssigned = decodeNyctTripDescriptor(bytes: bytes, range: nyctRange)
                }
            } else if !r.skipField(wireType: wire) {
                break
            }
        }
        return (tripId, routeId, isAssigned)
    }

    private static func decodeNyctTripDescriptor(
        bytes: UnsafeBufferPointer<UInt8>,
        range: Range<Int>
    ) -> Bool? {
        var r = WireReader(bytes: bytes, start: range.lowerBound, end: range.upperBound)
        var isAssigned: Bool?
        while r.hasMore {
            guard let tag = r.readVarint() else { break }
            let field = tag >> 3
            let wire = UInt8(tag & 0x07)
            if field == 2 && wire == 0 {
                isAssigned = (r.readVarint() ?? 0) != 0
            } else if !r.skipField(wireType: wire) {
                break
            }
        }
        return isAssigned
    }

    private static func decodeStopTimeUpdate(
        bytes: UnsafeBufferPointer<UInt8>,
        range: Range<Int>
    ) -> (
        stopId: String,
        arrivalTime: TimeInterval?,
        departureTime: TimeInterval?,
        scheduleRelationship: UInt64?,
        scheduledTrack: String?,
        actualTrack: String?
    ) {
        var r = WireReader(bytes: bytes, start: range.lowerBound, end: range.upperBound)
        var stopId = ""
        var arrivalTime: TimeInterval?
        var departureTime: TimeInterval?
        var scheduleRelationship: UInt64?
        var scheduledTrack: String?
        var actualTrack: String?

        while r.hasMore {
            guard let tag = r.readVarint() else { break }
            let field = tag >> 3
            let wire = UInt8(tag & 0x07)
            if field == 2 && wire == 2 {
                if let evRange = r.readLengthRange() {
                    arrivalTime = decodeStopTimeEvent(bytes: bytes, range: evRange)
                }
            } else if field == 3 && wire == 2 {
                if let evRange = r.readLengthRange() {
                    departureTime = decodeStopTimeEvent(bytes: bytes, range: evRange)
                }
            } else if field == 4 && wire == 2 {
                stopId = r.readString() ?? ""
            } else if field == 5 && wire == 0 {
                scheduleRelationship = r.readVarint()
            } else if field == 1001 && wire == 2 {
                if let nyctRange = r.readLengthRange() {
                    let tracks = decodeNyctStopTimeUpdate(bytes: bytes, range: nyctRange)
                    scheduledTrack = tracks.scheduled
                    actualTrack = tracks.actual
                }
            } else if !r.skipField(wireType: wire) {
                break
            }
        }
        return (stopId, arrivalTime, departureTime, scheduleRelationship, scheduledTrack, actualTrack)
    }

    private static func decodeStopTimeEvent(
        bytes: UnsafeBufferPointer<UInt8>,
        range: Range<Int>
    ) -> TimeInterval? {
        var r = WireReader(bytes: bytes, start: range.lowerBound, end: range.upperBound)
        var time: TimeInterval?
        while r.hasMore {
            guard let tag = r.readVarint() else { break }
            let field = tag >> 3
            let wire = UInt8(tag & 0x07)
            if field == 2 && wire == 0 {
                if let raw = r.readVarint() {
                    time = TimeInterval(Int64(bitPattern: raw))
                }
            } else if !r.skipField(wireType: wire) {
                break
            }
        }
        return time
    }

    private static func decodeNyctStopTimeUpdate(
        bytes: UnsafeBufferPointer<UInt8>,
        range: Range<Int>
    ) -> (scheduled: String?, actual: String?) {
        var r = WireReader(bytes: bytes, start: range.lowerBound, end: range.upperBound)
        var scheduled: String?
        var actual: String?
        while r.hasMore {
            guard let tag = r.readVarint() else { break }
            let field = tag >> 3
            let wire = UInt8(tag & 0x07)
            if field == 1 && wire == 2 {
                scheduled = r.readString()
            } else if field == 2 && wire == 2 {
                actual = r.readString()
            } else if !r.skipField(wireType: wire) {
                break
            }
        }
        return (scheduled, actual)
    }

    private static func directionCode(from stopId: String) -> DirectionCode? {
        guard let last = stopId.last else { return nil }
        if last == "N" { return .north }
        if last == "S" { return .south }
        return nil
    }
}
