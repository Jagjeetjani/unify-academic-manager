import SwiftUI
import WidgetKit

// MARK: - Adaptive OLED Dark / Frosted Light Palette

private struct WidgetPalette {
    let scheme: ColorScheme

    var isDark: Bool { scheme == .dark }
    var surface: Color { isDark ? Color(red: 0.043, green: 0.043, blue: 0.051) : Color.white }
    var subtle: Color { isDark ? Color(red: 0.11, green: 0.11, blue: 0.118) : Color(red: 0.949, green: 0.949, blue: 0.969) }
    var textPrimary: Color { isDark ? .white : Color(red: 0.059, green: 0.09, blue: 0.165) }
    var textSecondary: Color { isDark ? Color(red: 0.596, green: 0.596, blue: 0.624) : Color(red: 0.392, green: 0.455, blue: 0.545) }
    var blue: Color { isDark ? Color(red: 0.039, green: 0.518, blue: 1.0) : Color(red: 0.0, green: 0.478, blue: 1.0) }
    var blueBg: Color { blue.opacity(isDark ? 0.18 : 0.12) }
    var amber: Color { isDark ? Color(red: 1.0, green: 0.624, blue: 0.039) : Color(red: 0.961, green: 0.620, blue: 0.043) }
    var amberBg: Color { amber.opacity(isDark ? 0.18 : 0.14) }
    var amberText: Color { isDark ? Color(red: 1.0, green: 0.745, blue: 0.310) : Color(red: 0.706, green: 0.325, blue: 0.035) }
    var green: Color { isDark ? Color(red: 0.188, green: 0.820, blue: 0.345) : Color(red: 0.204, green: 0.780, blue: 0.349) }
    var greenBg: Color { green.opacity(isDark ? 0.18 : 0.14) }
    var greenText: Color { isDark ? Color(red: 0.290, green: 0.871, blue: 0.502) : Color(red: 0.082, green: 0.502, blue: 0.239) }
    var red: Color { isDark ? Color(red: 1.0, green: 0.271, blue: 0.227) : Color(red: 1.0, green: 0.231, blue: 0.188) }
    var redBg: Color { red.opacity(isDark ? 0.18 : 0.14) }
    var track: Color { isDark ? Color(red: 0.173, green: 0.173, blue: 0.180) : Color(red: 0.898, green: 0.898, blue: 0.918) }
    var divider: Color { isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08) }
}

private extension View {
    @ViewBuilder
    func unifyWidgetBackground(_ color: Color) -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            self.containerBackground(for: .widget) { color }
        } else {
            self.background(color)
        }
    }
}

private extension WidgetConfiguration {
    func unifyDisableContentMargins() -> some WidgetConfiguration {
        if #available(iOSApplicationExtension 17.0, *) {
            return self.contentMarginsDisabled()
        } else {
            return self
        }
    }
}

// MARK: - Timeline Entry & Provider

struct UnifyWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: UnifyWidgetSnapshot?
}

struct UnifyTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> UnifyWidgetEntry {
        UnifyWidgetEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (UnifyWidgetEntry) -> Void) {
        completion(UnifyWidgetEntry(date: Date(), snapshot: UnifyWidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UnifyWidgetEntry>) -> Void) {
        let now = Date()
        let snap = UnifyWidgetSnapshot.load()
        let dates = WidgetTimelineResolver.transitionDates(for: snap, from: now)
        let entries = dates.map { UnifyWidgetEntry(date: $0, snapshot: snap) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - 1. Smart Schedule Widget (systemMedium + iOS 16+ accessoryRectangular)

struct SmartScheduleWidget: Widget {
    let kind: String = "SmartScheduleWidget"

    private var families: [WidgetFamily] {
        if #available(iOSApplicationExtension 16.0, *) {
            return [.systemMedium, .accessoryRectangular]
        }
        return [.systemMedium]
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UnifyTimelineProvider()) { entry in
            SmartScheduleWidgetView(entry: entry)
        }
        .configurationDisplayName("Smart Schedule")
        .description("Next class, tomorrow preview, and automatic Exam Week mode.")
        .supportedFamilies(families)
        .unifyDisableContentMargins()
    }
}

struct SmartScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: UnifyWidgetEntry

    var body: some View {
        let state = WidgetTimelineResolver.resolveSchedule(entry.snapshot, at: entry.date)
        if #available(iOSApplicationExtension 16.0, *), family == .accessoryRectangular {
            lockScreenRectangularView(state: state)
        } else {
            mediumScheduleView(state: state)
        }
    }

    @ViewBuilder
    private func lockScreenRectangularView(state: ScheduleDisplayState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.lockHeader)
                .font(.caption2.weight(.bold))
                .foregroundColor(.secondary)
                .lineLimit(1)
            Text(state.title)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
            Text(state.lockSubline)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(URL(string: state.bodyDeepLink))
        .unifyWidgetBackground(.clear)
    }

    @ViewBuilder
    private func mediumScheduleView(state: ScheduleDisplayState) -> some View {
        let pal = WidgetPalette(scheme: colorScheme)
        let accent = state.isExamMode ? pal.amber : pal.blue
        let pillBg = state.isExamMode ? pal.amberBg : pal.blueBg
        let pillFg = state.isExamMode ? pal.amberText : pal.blue

        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(accent)
                .frame(width: 4)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 0) {
                Text(state.badgeText)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(pillFg)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(pillBg))

                Text(state.title)
                    .font(.system(size: 17.5, weight: .bold))
                    .foregroundColor(pal.textPrimary)
                    .lineLimit(1)
                    .padding(.top, 7)

                HStack(spacing: 10) {
                    Label(state.timeLabel, systemImage: "clock")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(pal.textSecondary)
                        .lineLimit(1)
                    if !state.isExamMode && !state.roomLabel.isEmpty {
                        Label(state.roomLabel, systemImage: "mappin.and.ellipse")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(pal.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.top, 4)

                Spacer(minLength: 6)

                if state.isExamMode {
                    HStack(spacing: 6) {
                        if !state.blockPill.isEmpty {
                            Text(state.blockPill)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(pal.textPrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(pal.subtle))
                        }
                        if !state.slotPill.isEmpty {
                            Text(state.slotPill)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(pal.textPrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(pal.subtle))
                        }
                        Spacer(minLength: 4)
                        Link(destination: URL(string: "unify://digital-id")!) {
                            Text("ID Pass ›")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(pal.blue))
                        }
                    }
                } else if !state.footerText.isEmpty {
                    Divider()
                        .background(pal.divider)
                        .padding(.bottom, 6)
                    Text(state.footerText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(pal.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .widgetURL(URL(string: state.bodyDeepLink))
        .unifyWidgetBackground(pal.surface)
    }
}

// MARK: - 2. Mess Menu + Quick QR Widget (systemMedium + systemSmall)

struct MessMenuWidget: Widget {
    let kind: String = "MessMenuWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UnifyTimelineProvider()) { entry in
            MessMenuWidgetView(entry: entry)
        }
        .configurationDisplayName("Mess Menu & QR")
        .description("Live meal menu with one-tap Mess QR pass.")
        .supportedFamilies([.systemMedium, .systemSmall])
        .unifyDisableContentMargins()
    }
}

struct MessMenuWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: UnifyWidgetEntry

    var body: some View {
        let state = WidgetTimelineResolver.resolveMess(entry.snapshot, at: entry.date)
        if family == .systemSmall {
            smallMessView(state: state)
        } else {
            mediumMessView(state: state)
        }
    }

    @ViewBuilder
    private func mediumMessView(state: MessDisplayState) -> some View {
        let pal = WidgetPalette(scheme: colorScheme)
        HStack(spacing: 12) {
            Link(destination: URL(string: "unify://mess-menu")!) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(state.pillText)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(pal.amberText)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(pal.amberBg))

                    Text(state.dishes.isEmpty ? state.smallTitle : state.dishes)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(pal.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 9)

                    Spacer(minLength: 6)

                    if !state.footerText.isEmpty {
                        Text(state.footerText)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(pal.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }

            Link(destination: URL(string: "unify://mess-qr")!) {
                VStack(spacing: 6) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Show QR")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 82)
                .frame(maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(pal.blue)
                )
            }
        }
        .padding(14)
        .unifyWidgetBackground(pal.surface)
    }

    @ViewBuilder
    private func smallMessView(state: MessDisplayState) -> some View {
        let pal = WidgetPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(pal.amber)
                Text("Mess Today")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(pal.textSecondary)
                    .lineLimit(1)
            }

            Text(state.smallTitle)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(pal.textPrimary)
                .lineLimit(1)
                .padding(.top, 7)

            Text(state.dishes)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(pal.textSecondary)
                .lineLimit(3)
                .padding(.top, 4)

            Spacer(minLength: 4)

            Text("Tap for QR ›")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(pal.blue)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(13)
        .widgetURL(URL(string: "unify://mess-qr"))
        .unifyWidgetBackground(pal.surface)
    }
}

// MARK: - 3. Attendance Health Widget (systemSmall + iOS 16+ accessoryCircular)

struct AttendanceHealthWidget: Widget {
    let kind: String = "AttendanceHealthWidget"

    private var families: [WidgetFamily] {
        if #available(iOSApplicationExtension 16.0, *) {
            return [.systemSmall, .accessoryCircular]
        }
        return [.systemSmall]
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UnifyTimelineProvider()) { entry in
            AttendanceHealthWidgetView(entry: entry)
        }
        .configurationDisplayName("Attendance Health")
        .description("Live attendance percentage ring and safe/short status.")
        .supportedFamilies(families)
        .unifyDisableContentMargins()
    }
}

struct AttendanceHealthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: UnifyWidgetEntry

    var body: some View {
        let state = WidgetTimelineResolver.resolveAttendance(entry.snapshot)
        if #available(iOSApplicationExtension 16.0, *), family == .accessoryCircular {
            lockScreenCircularView(state: state)
        } else {
            smallAttendanceView(state: state)
        }
    }

    @available(iOSApplicationExtension 16.0, *)
    @ViewBuilder
    private func lockScreenCircularView(state: AttendanceDisplayState) -> some View {
        let progress = (state.signedIn && state.hasClasses && !state.privacyMasked)
            ? Double(state.percent) / 100.0
            : 0.0
        Gauge(value: progress) {
            Image(systemName: "graduationcap.fill")
        } currentValueLabel: {
            Text(state.centerText)
                .font(.system(size: 11, weight: .bold))
        }
        .gaugeStyle(.accessoryCircular)
        .widgetURL(URL(string: "unify://attendance"))
        .unifyWidgetBackground(.clear)
    }

    private func toneColors(
        for tone: AttendanceTone,
        palette pal: WidgetPalette
    ) -> (ring: Color, statusBg: Color, statusFg: Color) {
        switch tone {
        case .safe:
            return (pal.green, pal.greenBg, pal.greenText)
        case .warn:
            return (pal.amber, pal.amberBg, pal.amberText)
        case .critical:
            return (pal.red, pal.redBg, pal.red)
        case .neutral:
            return (pal.track, pal.subtle, pal.textSecondary)
        }
    }

    private func smallAttendanceView(state: AttendanceDisplayState) -> some View {
        let pal = WidgetPalette(scheme: colorScheme)
        let colors = toneColors(for: state.tone, palette: pal)
        let ringColor = colors.ring
        let statusBg = colors.statusBg
        let statusFg = colors.statusFg
        let progress = (state.signedIn && state.hasClasses && !state.privacyMasked)
            ? CGFloat(state.percent) / 100.0
            : 0.0

        return VStack(spacing: 5) {
            Text("Attendance")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(pal.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            ZStack {
                Circle()
                    .stroke(pal.track, lineWidth: 7.5)
                if progress > 0 {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(ringColor, style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(state.centerText)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(pal.textPrimary)
            }
            .frame(width: 66, height: 66)

            Text(state.statusText)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(statusFg)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(statusBg))

            Text(state.footerText)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(pal.textSecondary)
                .lineLimit(1)
        }
        .padding(12)
        .widgetURL(URL(string: "unify://attendance"))
        .unifyWidgetBackground(pal.surface)
    }
}

// MARK: - Bundle Registration

@main
struct UnifyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        SmartScheduleWidget()
        MessMenuWidget()
        AttendanceHealthWidget()
    }
}
