import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct MTASubwayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SubwayLiveActivityAttributes.self) { context in
            SubwayLockScreenLiveActivityView(context: context)
                .widgetURL(URL(string: "mta-visualiser://station/\(context.attributes.stationId)"))
                .activityBackgroundTint(MTASignPalette.enamelBlack)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let primary = context.state.primaryTrain
            let walkMins = context.attributes.walkMinutes

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 28, height: 2)
                        Text(context.attributes.stationName)
                            .font(MTAFont.bold(13))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(context.attributes.directionLabel)
                            .font(MTAFont.medium(10.5))
                            .foregroundStyle(MTASignPalette.mutedText)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 6) {
                        Button(intent: RefreshLiveActivityIntent(activityId: context.activityID)) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(MTASignPalette.pillFill)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Button(intent: EndLiveActivityIntent(activityId: context.activityID)) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Color(white: 0.82))
                                .frame(width: 26, height: 26)
                                .background(MTASignPalette.pillFill)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.trailing, 2)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    if let primary {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                SubwayBulletView(
                                    route: primary.route,
                                    isExpress: primary.isExpress,
                                    size: 30
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(primary.destination)
                                        .font(MTAFont.bold(14.5))
                                        .tracking(-0.2)
                                        .foregroundStyle(.white)
                                        .lineLimit(1)

                                    HStack(spacing: 5) {
                                        Text("Arrives \(shortClock(primary.arrivalDate))")
                                            .font(MTAFont.medium(11))
                                            .monospacedDigit()
                                            .foregroundStyle(MTASignPalette.mutedText)
                                        if let track = primary.track {
                                            Text("· Trk \(track)")
                                                .font(MTAFont.medium(11))
                                                .foregroundStyle(MTASignPalette.mutedText)
                                        }
                                    }
                                }

                                Spacer(minLength: 4)

                                LiveCountdownStack(
                                    train: primary,
                                    walkMinutes: walkMins,
                                    fetchedAt: context.state.fetchedAt,
                                    compact: true
                                )
                            }

                            if !context.state.backupTrains.isEmpty {
                                Rectangle()
                                    .fill(MTASignPalette.divider)
                                    .frame(height: 0.75)

                                HStack(spacing: 10) {
                                    Text("NEXT")
                                        .font(MTAFont.bold(9.5))
                                        .tracking(0.4)
                                        .foregroundStyle(MTASignPalette.mutedText)

                                    ForEach(context.state.backupTrains) { train in
                                        HStack(spacing: 4) {
                                            SubwayBulletView(
                                                route: train.route,
                                                isExpress: train.isExpress,
                                                size: 16
                                            )
                                            Text(shortClock(train.arrivalDate))
                                                .font(MTAFont.medium(11))
                                                .monospacedDigit()
                                                .foregroundStyle(Color(white: 0.85))
                                        }
                                    }
                                    Spacer()
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 2)
                    } else {
                        Text(context.state.errorMessage ?? "No upcoming trains · Tap ↻")
                            .font(MTAFont.medium(12))
                            .foregroundStyle(MTASignPalette.mutedText)
                            .padding(.vertical, 6)
                    }
                }
            } compactLeading: {
                if let primary {
                    SubwayBulletView(
                        route: primary.route,
                        isExpress: primary.isExpress,
                        size: 20
                    )
                } else {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
            } compactTrailing: {
                if let primary {
                    CompactIslandCountdown(
                        train: primary,
                        walkMinutes: walkMins,
                        fetchedAt: context.state.fetchedAt
                    )
                } else {
                    Text("--")
                        .font(MTAFont.bold(12))
                        .foregroundStyle(MTASignPalette.mutedText)
                }
            } minimal: {
                if let primary {
                    SubwayBulletView(
                        route: primary.route,
                        isExpress: primary.isExpress,
                        size: 20
                    )
                } else {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .widgetURL(URL(string: "mta-visualiser://station/\(context.attributes.stationId)"))
            .keylineTint(.white)
        }
    }
}

// MARK: - Lock Screen / Banner Vignelli View

private struct SubwayLockScreenLiveActivityView: View {
    let context: ActivityViewContext<SubwayLiveActivityAttributes>

    var body: some View {
        let primary = context.state.primaryTrain
        let walkMins = context.attributes.walkMinutes

        VStack(alignment: .leading, spacing: 10) {
            // Iconic Vignelli white top rule + station header
            VStack(alignment: .leading, spacing: 6) {
                Rectangle()
                    .fill(Color.white)
                    .frame(height: 2)

                HStack(alignment: .center, spacing: 6) {
                    Text(context.attributes.stationName)
                        .font(MTAFont.bold(14.5))
                        .tracking(-0.3)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(context.attributes.directionLabel)
                        .font(MTAFont.medium(10.5))
                        .foregroundStyle(MTASignPalette.mutedText)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    // In-place Refresh Pill (never opens app)
                    Button(intent: RefreshLiveActivityIntent(activityId: context.activityID)) {
                        HStack(spacing: 4) {
                            if context.state.isStale {
                                Image(systemName: "wifi.slash")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.orange)
                            } else {
                                Text(shortClock(context.state.fetchedAt))
                                    .font(MTAFont.medium(10))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(white: 0.82))
                            }
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3.5)
                        .background(MTASignPalette.pillFill)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    // Dismiss Live Activity button
                    Button(intent: EndLiveActivityIntent(activityId: context.activityID)) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color(white: 0.82))
                            .frame(width: 22, height: 22)
                            .background(MTASignPalette.pillFill)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Primary Tracked Train + Live Countdown
            if let primary {
                HStack(alignment: .center, spacing: 10) {
                    SubwayBulletView(
                        route: primary.route,
                        isExpress: primary.isExpress,
                        size: 32
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(primary.destination)
                            .font(MTAFont.bold(15.5))
                            .tracking(-0.25)
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        HStack(spacing: 5) {
                            Text("Train \(shortClock(primary.arrivalDate))")
                                .font(MTAFont.medium(11.5))
                                .monospacedDigit()
                                .foregroundStyle(MTASignPalette.mutedText)

                            if let track = primary.track {
                                Text("· Trk \(track)")
                                    .font(MTAFont.medium(11.5))
                                    .foregroundStyle(MTASignPalette.mutedText)
                            }

                            if walkMins > 0 {
                                Text("· \(walkMins)m walk")
                                    .font(MTAFont.medium(11.5))
                                    .foregroundStyle(MTASignPalette.mutedText)
                            }
                        }
                        .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    LiveCountdownStack(
                        train: primary,
                        walkMinutes: walkMins,
                        fetchedAt: context.state.fetchedAt,
                        compact: false
                    )
                }
            } else {
                Text(context.state.errorMessage ?? "No upcoming trains · Tap ↻")
                    .font(MTAFont.medium(13))
                    .foregroundStyle(.orange)
            }

            // Backup Trains Row
            if !context.state.backupTrains.isEmpty {
                Rectangle()
                    .fill(MTASignPalette.divider)
                    .frame(height: 0.75)

                HStack(spacing: 12) {
                    Text("NEXT")
                        .font(MTAFont.bold(9.5))
                        .tracking(0.4)
                        .foregroundStyle(MTASignPalette.mutedText)

                    ForEach(context.state.backupTrains) { train in
                        HStack(spacing: 5) {
                            SubwayBulletView(
                                route: train.route,
                                isExpress: train.isExpress,
                                size: 17
                            )
                            Text(shortClock(train.arrivalDate))
                                .font(MTAFont.medium(11.5))
                                .monospacedDigit()
                                .foregroundStyle(.white)

                            if train.arrivalDate > context.state.fetchedAt {
                                Text(
                                    timerInterval: context.state.fetchedAt...train.arrivalDate,
                                    countsDown: true
                                )
                                .font(MTAFont.medium(11))
                                .monospacedDigit()
                                .foregroundStyle(MTASignPalette.mutedText)
                                .frame(maxWidth: 44, alignment: .leading)
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

// MARK: - Live Ticking Countdown Helpers

private struct LiveCountdownStack: View {
    let train: SubwayLiveActivityAttributes.TrackedTrain
    let walkMinutes: Int
    let fetchedAt: Date
    let compact: Bool

    var body: some View {
        let leaveDate = train.leaveDate(walkMinutes: walkMinutes)

        VStack(alignment: .trailing, spacing: 2) {
            if walkMinutes > 0 {
                if leaveDate > fetchedAt {
                    HStack(spacing: 3) {
                        Image(systemName: "figure.walk")
                            .font(.system(size: compact ? 10 : 11, weight: .bold))
                        Text(timerInterval: fetchedAt...leaveDate, countsDown: true)
                            .font(MTAFont.bold(compact ? 15 : 17))
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                    }
                    .foregroundStyle(MTASignPalette.approachingGreen)
                    .frame(maxWidth: 88, alignment: .trailing)

                    HStack(spacing: 3) {
                        Text("Train")
                            .font(MTAFont.medium(10))
                        if train.arrivalDate > fetchedAt {
                            Text(timerInterval: fetchedAt...train.arrivalDate, countsDown: true)
                                .font(MTAFont.medium(10))
                                .monospacedDigit()
                                .multilineTextAlignment(.trailing)
                        } else {
                            Text("Due")
                                .font(MTAFont.medium(10))
                        }
                    }
                    .foregroundStyle(MTASignPalette.mutedText)
                    .frame(maxWidth: 88, alignment: .trailing)
                } else {
                    Text("LEAVE NOW")
                        .font(MTAFont.bold(compact ? 11.5 : 12.5))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.orange)
                        .clipShape(Capsule())

                    if train.arrivalDate > fetchedAt {
                        Text(timerInterval: fetchedAt...train.arrivalDate, countsDown: true)
                            .font(MTAFont.bold(11.5))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80, alignment: .trailing)
                    }
                }
            } else {
                if train.arrivalDate > fetchedAt {
                    Text(timerInterval: fetchedAt...train.arrivalDate, countsDown: true)
                        .font(MTAFont.bold(compact ? 17 : 20))
                        .monospacedDigit()
                        .foregroundStyle(MTASignPalette.approachingGreen)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 80, alignment: .trailing)
                } else {
                    Text("Due")
                        .font(MTAFont.bold(compact ? 17 : 20))
                        .foregroundStyle(MTASignPalette.approachingGreen)
                }
            }
        }
    }
}

private struct CompactIslandCountdown: View {
    let train: SubwayLiveActivityAttributes.TrackedTrain
    let walkMinutes: Int
    let fetchedAt: Date

    var body: some View {
        let leaveDate = train.leaveDate(walkMinutes: walkMinutes)

        if walkMinutes > 0 {
            if leaveDate > fetchedAt {
                HStack(spacing: 2) {
                    Image(systemName: "figure.walk")
                        .font(.system(size: 10, weight: .bold))
                    Text(timerInterval: fetchedAt...leaveDate, countsDown: true)
                        .font(MTAFont.bold(12.5))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 42, alignment: .trailing)
                }
                .foregroundStyle(MTASignPalette.approachingGreen)
            } else if train.arrivalDate > fetchedAt {
                Text(timerInterval: fetchedAt...train.arrivalDate, countsDown: true)
                    .font(MTAFont.bold(12.5))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 46, alignment: .trailing)
            } else {
                Text("GO")
                    .font(MTAFont.bold(12.5))
                    .foregroundStyle(.orange)
            }
        } else {
            if train.arrivalDate > fetchedAt {
                Text(timerInterval: fetchedAt...train.arrivalDate, countsDown: true)
                    .font(MTAFont.bold(12.5))
                    .monospacedDigit()
                    .foregroundStyle(MTASignPalette.approachingGreen)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 46, alignment: .trailing)
            } else {
                Text("Due")
                    .font(MTAFont.bold(12.5))
                    .foregroundStyle(MTASignPalette.approachingGreen)
            }
        }
    }
}

private func shortClock(_ date: Date) -> String {
    date.formatted(
        Date.FormatStyle().hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits)
    )
}
