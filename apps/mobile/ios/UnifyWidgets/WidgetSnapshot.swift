import Foundation

struct UnifyWidgetSnapshot: Codable {
    let schemaVersion: Int?
    let signedIn: Bool
    let updatedAtEpochMs: Int64?
    let use24Hour: Bool?
    let privacyMasked: Bool?
    let isDayScholar: Bool?
    let stayMode: String?
    let goalPercent: Int?
    let examWindowHours: Int?
    let attendance: WidgetAttendanceData?
    let schedule: WidgetScheduleData?
    let exams: [WidgetExamItem]?
    let mess: WidgetMessData?
    let duo: WidgetDuoData?

    static let appGroupId = "group.com.cupulse.cuPulse"
    static let snapshotKey = "unify_widget_snapshot_v1"
    static let snapshotFileName = "unify_widget_snapshot_v1.json"

    static func load() -> UnifyWidgetSnapshot? {
        let decoder = JSONDecoder()
        if let defaults = UserDefaults(suiteName: appGroupId),
           let raw = defaults.string(forKey: snapshotKey),
           let data = raw.data(using: .utf8),
           let parsed = try? decoder.decode(UnifyWidgetSnapshot.self, from: data) {
            return parsed
        }
        if let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupId
        ) {
            let fileURL = containerURL.appendingPathComponent(snapshotFileName)
            if let data = try? Data(contentsOf: fileURL),
               let parsed = try? decoder.decode(UnifyWidgetSnapshot.self, from: data) {
                return parsed
            }
        }
        return nil
    }
}

struct WidgetAttendanceData: Codable {
    let hasClasses: Bool?
    let totalSubjects: Int?
    let goalPercent: Int?
    let privacyMasked: Bool?
    let overallPercent: Double?
    let overallRounded: Int?
    let overallLabel: String?
    let safeCount: Int?
    let shortCount: Int?
}

struct WidgetScheduleData: Codable {
    let days: [String: [WidgetSlotItem]]?
    let weeklyByDay: [String: [WidgetSlotItem]]?
    let holidays: [String: String]?
    let workingSaturdays: [String: String]?
}

struct WidgetSlotItem: Codable {
    let subject: String?
    let code: String?
    let room: String?
    let startMinutes: Int?
    let endMinutes: Int?
    let startLabel: String?
    let endLabel: String?
    let startEpochMs: Int64?
    let endEpochMs: Int64?
    let sessionType: String?
    let attendancePercent: Int?
    let isShort: Bool?
}

struct WidgetExamItem: Codable {
    let subject: String?
    let code: String?
    let startEpochMs: Int64?
    let endEpochMs: Int64?
    let dateKey: String?
    let dateLabel: String?
    let timeLabel: String?
    let mode: String?
    let block: String?
    let slot: String?
    let room: String?
    let stage: String?
}

struct WidgetMessData: Codable {
    let available: Bool?
    let isDayScholar: Bool?
    let stayMode: String?
    let days: [String: [WidgetMealItem]]?
}

struct WidgetDuoData: Codable {
    let isPaired: Bool?
    let partnerName: String?
    let statusLine: String?
    let nextFreeLine: String?
    let isFreeNow: Bool?
    let pingText: String?
    let pingAt: String?
    let focusEndAt: String?
    let focusLabel: String?
    let updatedAt: String?
}

struct DuoDisplayState {
    let isPaired: Bool
    let partnerName: String
    let statusLine: String
    let nextFreeLine: String
    let isFreeNow: Bool
    let freshPingText: String?
    let activeFocusEnd: Date?
    let focusLabel: String?
}

struct WidgetMealItem: Codable {
    let key: String?
    let name: String?
    let startEpochMs: Int64?
    let endEpochMs: Int64?
    let startLabel: String?
    let endLabel: String?
    let windowLabel: String?
    let dishes: String?
    let isSplit: Bool?
}

struct ResolvedSlot {
    let subject: String
    let room: String
    let startMs: Int64
    let endMs: Int64
    let startLabel: String
    let endLabel: String
}

struct ScheduleDisplayState {
    let signedIn: Bool
    let isExamMode: Bool
    let hasClass: Bool
    let badgeText: String
    let lockHeader: String
    let title: String
    let timeLabel: String
    let roomLabel: String
    let footerText: String
    let lockSubline: String
    let blockPill: String
    let slotPill: String
    let bodyDeepLink: String
}

struct MessDisplayState {
    let signedIn: Bool
    let available: Bool
    let isDayScholar: Bool
    let pillText: String
    let smallTitle: String
    let dishes: String
    let footerText: String
}

enum AttendanceTone {
    case safe
    case warn
    case critical
    case neutral
}

struct AttendanceDisplayState {
    let signedIn: Bool
    let hasClasses: Bool
    let privacyMasked: Bool
    let percent: Int
    let centerText: String
    let statusText: String
    let footerText: String
    let tone: AttendanceTone
}

enum WidgetTimelineResolver {
    private static let hourMs: Int64 = 3_600_000
    private static let dayMs: Int64 = 86_400_000

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let shortDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE"
        return f
    }()

    private static func epochMs(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }

    private static func sameDay(_ aMs: Int64, _ bMs: Int64) -> Bool {
        let a = Date(timeIntervalSince1970: Double(aMs) / 1000.0)
        let b = Date(timeIntervalSince1970: Double(bMs) / 1000.0)
        return Calendar.current.isDate(a, inSameDayAs: b)
    }

    private static func slots(for date: Date, in snap: UnifyWidgetSnapshot) -> [ResolvedSlot] {
        guard let schedule = snap.schedule else { return [] }
        let dk = dayKeyFormatter.string(from: date)
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: date)
        let dayStartMs = epochMs(dayStart)

        let rawItems: [WidgetSlotItem]
        if let dated = schedule.days?[dk] {
            rawItems = dated
        } else {
            let short = shortDayFormatter.string(from: date)
            rawItems = schedule.weeklyByDay?[short] ?? []
        }

        return rawItems.compactMap { item in
            var startMs = item.startEpochMs ?? 0
            var endMs = item.endEpochMs ?? 0
            if startMs == 0 || endMs == 0 {
                guard let sm = item.startMinutes, let em = item.endMinutes, em > sm else {
                    return nil
                }
                startMs = dayStartMs + Int64(sm) * 60_000
                endMs = dayStartMs + Int64(em) * 60_000
            }
            return ResolvedSlot(
                subject: (item.subject ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                room: (item.room ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                startMs: startMs,
                endMs: endMs,
                startLabel: (item.startLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                endLabel: (item.endLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }.sorted { $0.startMs < $1.startMs }
    }

    static func resolveSchedule(_ snap: UnifyWidgetSnapshot?, at date: Date) -> ScheduleDisplayState {
        guard let snap = snap, snap.signedIn else {
            return ScheduleDisplayState(
                signedIn: false,
                isExamMode: false,
                hasClass: false,
                badgeText: "UNIFY",
                lockHeader: "UNIFY",
                title: "Sign in to Unify",
                timeLabel: "Sync your timetable & exams",
                roomLabel: "",
                footerText: "",
                lockSubline: "Open Unify to sync",
                blockPill: "",
                slotPill: "",
                bodyDeepLink: "unify://timetable"
            )
        }

        let nowMs = epochMs(date)
        let examWindowHours = max(1, snap.examWindowHours ?? 72)
        if let exams = snap.exams {
            for exam in exams {
                let startMs = exam.startEpochMs ?? 0
                let endMs = exam.endEpochMs ?? (startMs + 3 * hourMs)
                if endMs <= nowMs { continue }
                let diffMs = startMs - nowMs
                let isToday = sameDay(startMs, nowMs)
                if diffMs <= Int64(examWindowHours) * hourMs || isToday {
                    let isTomorrow = sameDay(startMs, nowMs + dayMs)
                    let dateUpper = (exam.dateLabel ?? "").uppercased()
                    let badge = isToday
                        ? "NEXT EXAM · TODAY"
                        : (isTomorrow ? "NEXT EXAM · TOMORROW" : "NEXT EXAM · \(dateUpper)")
                    let mode = (exam.mode ?? "Offline").isEmpty ? "Offline" : (exam.mode ?? "Offline")
                    let timeStr = (exam.timeLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let block = (exam.block ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let slot = (exam.slot ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let lockSub = [
                        block.isEmpty ? "" : "Block \(block)",
                        slot.isEmpty ? "" : "Slot \(slot)"
                    ].filter { !$0.isEmpty }.joined(separator: " · ")
                    return ScheduleDisplayState(
                        signedIn: true,
                        isExamMode: true,
                        hasClass: true,
                        badgeText: badge,
                        lockHeader: timeStr.isEmpty ? "EXAM" : "EXAM · \(timeStr)",
                        title: (exam.subject ?? "Upcoming Exam").isEmpty ? "Upcoming Exam" : (exam.subject ?? "Upcoming Exam"),
                        timeLabel: timeStr.isEmpty ? mode : "\(timeStr) · \(mode)",
                        roomLabel: (exam.room ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        footerText: "",
                        lockSubline: lockSub.isEmpty ? mode : lockSub,
                        blockPill: block.isEmpty ? "" : "Block \(block)",
                        slotPill: slot.isEmpty ? "" : "Slot \(slot)",
                        bodyDeepLink: "unify://datesheet"
                    )
                }
                break
            }
        }

        let todayKey = dayKeyFormatter.string(from: date)
        if let holidayTitle = snap.schedule?.holidays?[todayKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !holidayTitle.isEmpty {
            return ScheduleDisplayState(
                signedIn: true,
                isExamMode: false,
                hasClass: false,
                badgeText: "CAMPUS HOLIDAY",
                lockHeader: "HOLIDAY",
                title: "Campus Holiday · \(holidayTitle)",
                timeLabel: "No regular classes scheduled",
                roomLabel: "",
                footerText: "Tap to view academic calendar",
                lockSubline: holidayTitle,
                blockPill: "",
                slotPill: "",
                bodyDeepLink: "unify://calendar"
            )
        }
        let workingSatNote = snap.schedule?.workingSaturdays?[todayKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let todaySlots = slots(for: date, in: snap)
        let activeIdx = todaySlots.firstIndex { $0.startMs <= nowMs && $0.endMs > nowMs }
        let nextIdx = todaySlots.firstIndex { $0.startMs > nowMs }

        if let idx = activeIdx ?? nextIdx {
            let slot = todaySlots[idx]
            let isLive = activeIdx != nil
            let thenSlot = (idx + 1 < todaySlots.count) ? todaySlots[idx + 1] : nil
            let footer = thenSlot.map { "Up Next · \($0.startLabel) \($0.subject)" }
                ?? (workingSatNote.isEmpty ? "Last class of the day" : workingSatNote)
            return ScheduleDisplayState(
                signedIn: true,
                isExamMode: false,
                hasClass: true,
                badgeText: isLive ? "LIVE NOW" : "NEXT CLASS",
                lockHeader: isLive ? "NOW · \(slot.endLabel)" : "NEXT · \(slot.startLabel)",
                title: slot.subject.isEmpty ? "Class" : slot.subject,
                timeLabel: isLive ? "\(slot.startLabel) – \(slot.endLabel)" : slot.startLabel,
                roomLabel: slot.room,
                footerText: footer,
                lockSubline: slot.room.isEmpty ? slot.startLabel : slot.room,
                blockPill: "",
                slotPill: "",
                bodyDeepLink: "unify://timetable"
            )
        }

        if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: date) {
            let tomorrowSlots = slots(for: tomorrow, in: snap)
            if let first = tomorrowSlots.first {
                let second = tomorrowSlots.count > 1 ? tomorrowSlots[1] : nil
                let footer = second.map { "Up Next · \($0.startLabel) \($0.subject)" } ?? "First class tomorrow"
                return ScheduleDisplayState(
                    signedIn: true,
                    isExamMode: false,
                    hasClass: true,
                    badgeText: "TOMORROW",
                    lockHeader: "TMR · \(first.startLabel)",
                    title: first.subject.isEmpty ? "Class" : first.subject,
                    timeLabel: first.startLabel,
                    roomLabel: first.room,
                    footerText: footer,
                    lockSubline: first.room.isEmpty ? first.startLabel : first.room,
                    blockPill: "",
                    slotPill: "",
                    bodyDeepLink: "unify://timetable"
                )
            }
        }

        return ScheduleDisplayState(
            signedIn: true,
            isExamMode: false,
            hasClass: false,
            badgeText: "SCHEDULE",
            lockHeader: "SCHEDULE",
            title: "No classes scheduled",
            timeLabel: "Enjoy your day off",
            roomLabel: "",
            footerText: "Tap to view full timetable",
            lockSubline: "No classes today",
            blockPill: "",
            slotPill: "",
            bodyDeepLink: "unify://timetable"
        )
    }

    static func resolveMess(_ snap: UnifyWidgetSnapshot?, at date: Date) -> MessDisplayState {
        guard let snap = snap, snap.signedIn else {
            return MessDisplayState(
                signedIn: false,
                available: false,
                isDayScholar: false,
                pillText: "MESS",
                smallTitle: "Sign in to Unify",
                dishes: "View today's hostel mess menu & quick QR",
                footerText: ""
            )
        }
        let isDayScholar = snap.mess?.isDayScholar ?? snap.isDayScholar ?? false
        if isDayScholar {
            return MessDisplayState(
                signedIn: true,
                available: false,
                isDayScholar: true,
                pillText: "DAY SCHOLAR",
                smallTitle: "Hostel Mess",
                dishes: "Day Scholar mode is active in Unify.",
                footerText: "Tap to view weekly menu"
            )
        }
        guard let mess = snap.mess, mess.available == true, let days = mess.days else {
            return MessDisplayState(
                signedIn: true,
                available: false,
                isDayScholar: false,
                pillText: "MESS TODAY",
                smallTitle: "Menu unavailable",
                dishes: "Open Unify to refresh the weekly mess menu.",
                footerText: "Hostel Mess · Today"
            )
        }

        let nowMs = epochMs(date)
        let todayKey = dayKeyFormatter.string(from: date)
        if let todayMeals = days[todayKey] {
            for (idx, meal) in todayMeals.enumerated() {
                let startMs = meal.startEpochMs ?? 0
                let endMs = meal.endEpochMs ?? 0
                if endMs <= nowMs { continue }
                let isLive = startMs <= nowMs && endMs > nowMs
                let name = meal.name ?? "Meal"
                let startLabel = meal.startLabel ?? ""
                let windowLabel = meal.windowLabel ?? startLabel
                let pill = isLive
                    ? "\(name.uppercased()) · \(windowLabel)"
                    : "\(name.uppercased()) · \(startLabel)"
                let footer: String
                if idx + 1 < todayMeals.count {
                    let next = todayMeals[idx + 1]
                    footer = "Next: \(next.name ?? "") · \(next.startLabel ?? "")"
                } else {
                    footer = "Hostel Mess · Today"
                }
                return MessDisplayState(
                    signedIn: true,
                    available: true,
                    isDayScholar: false,
                    pillText: pill,
                    smallTitle: "\(name) · \(startLabel)",
                    dishes: meal.dishes ?? "",
                    footerText: footer
                )
            }
        }

        if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: date),
           let first = days[dayKeyFormatter.string(from: tomorrow)]?.first {
            let name = first.name ?? "Breakfast"
            let startLabel = first.startLabel ?? ""
            return MessDisplayState(
                signedIn: true,
                available: true,
                isDayScholar: false,
                pillText: "TOMORROW · \(name.uppercased())",
                smallTitle: "\(name) · \(startLabel)",
                dishes: first.dishes ?? "",
                footerText: "Starts tomorrow at \(startLabel)"
            )
        }

        return MessDisplayState(
            signedIn: true,
            available: false,
            isDayScholar: false,
            pillText: "MESS TODAY",
            smallTitle: "Menu unavailable",
            dishes: "Open Unify to refresh the weekly mess menu.",
            footerText: "Hostel Mess · Today"
        )
    }

    static func resolveAttendance(_ snap: UnifyWidgetSnapshot?) -> AttendanceDisplayState {
        guard let snap = snap, snap.signedIn else {
            return AttendanceDisplayState(
                signedIn: false,
                hasClasses: false,
                privacyMasked: false,
                percent: 0,
                centerText: "—",
                statusText: "Sign in",
                footerText: "Open Unify",
                tone: .neutral
            )
        }
        let att = snap.attendance
        let goal = att?.goalPercent ?? snap.goalPercent ?? 75
        let hasClasses = att?.hasClasses ?? false
        let masked = att?.privacyMasked ?? snap.privacyMasked ?? false
        if !hasClasses {
            return AttendanceDisplayState(
                signedIn: true,
                hasClasses: false,
                privacyMasked: false,
                percent: 0,
                centerText: "0%",
                statusText: "No classes yet",
                footerText: "Goal \(goal)%",
                tone: .neutral
            )
        }
        if masked {
            return AttendanceDisplayState(
                signedIn: true,
                hasClasses: true,
                privacyMasked: true,
                percent: 0,
                centerText: "••%",
                statusText: "Protected",
                footerText: "Protected · Goal \(goal)%",
                tone: .neutral
            )
        }
        let rounded = max(0, min(100, att?.overallRounded ?? 0))
        let safeCount = att?.safeCount ?? 0
        let shortCount = att?.shortCount ?? 0
        let total = safeCount + shortCount
        let tone: AttendanceTone
        if shortCount == 0 && rounded >= goal {
            tone = .safe
        } else if shortCount == 1 || rounded >= goal - 5 {
            tone = .warn
        } else {
            tone = .critical
        }
        let statusText = shortCount == 0 ? "All Safe" : "\(shortCount) Short"
        let footerText = total > 0 ? "\(safeCount)/\(total) safe · Goal \(goal)%" : "Goal \(goal)%"
        return AttendanceDisplayState(
            signedIn: true,
            hasClasses: true,
            privacyMasked: false,
            percent: rounded,
            centerText: "\(rounded)%",
            statusText: statusText,
            footerText: footerText,
            tone: tone
        )
    }

    static func parseISODate(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }

    static func resolveDuo(_ snap: UnifyWidgetSnapshot?, at date: Date) -> DuoDisplayState {
        guard let duo = snap?.duo, duo.isPaired == true else {
            return DuoDisplayState(
                isPaired: false,
                partnerName: "",
                statusLine: "Pair with a friend in Unify",
                nextFreeLine: "",
                isFreeNow: false,
                freshPingText: nil,
                activeFocusEnd: nil,
                focusLabel: nil
            )
        }
        let name = (duo.partnerName ?? "Partner").trimmingCharacters(in: .whitespacesAndNewlines)
        let status = (duo.statusLine ?? "Paired").trimmingCharacters(in: .whitespacesAndNewlines)
        let nextFree = (duo.nextFreeLine ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        var freshPing: String?
        if let rawPing = duo.pingText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawPing.isEmpty,
           let pingDate = parseISODate(duo.pingAt) {
            let age = date.timeIntervalSince(pingDate)
            if age >= -120 && age < 900 {
                freshPing = rawPing
            }
        }

        var focusEnd: Date?
        if let end = parseISODate(duo.focusEndAt), end > date {
            focusEnd = end
        }

        return DuoDisplayState(
            isPaired: true,
            partnerName: name.isEmpty ? "Partner" : name,
            statusLine: status.isEmpty ? "Paired" : status,
            nextFreeLine: nextFree,
            isFreeNow: duo.isFreeNow == true,
            freshPingText: freshPing,
            activeFocusEnd: focusEnd,
            focusLabel: focusEnd != nil ? duo.focusLabel : nil
        )
    }

    static func transitionDates(for snap: UnifyWidgetSnapshot?, from now: Date) -> [Date] {
        var dates: Set<Int64> = [epochMs(now)]
        let horizon = now.addingTimeInterval(24 * 3600)
        let nowMs = epochMs(now)
        let horizonMs = epochMs(horizon)

        if let midnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0),
            matchingPolicy: .nextTime
        ) {
            let ms = epochMs(midnight)
            if ms > nowMs && ms <= horizonMs { dates.insert(ms) }
        }

        if let snap = snap, snap.signedIn {
            for offset in 0...1 {
                if let d = Calendar.current.date(byAdding: .day, value: offset, to: now) {
                    for s in slots(for: d, in: snap) {
                        if s.startMs > nowMs && s.startMs <= horizonMs { dates.insert(s.startMs) }
                        if s.endMs > nowMs && s.endMs <= horizonMs { dates.insert(s.endMs) }
                    }
                    let key = dayKeyFormatter.string(from: d)
                    for m in snap.mess?.days?[key] ?? [] {
                        if let sm = m.startEpochMs, sm > nowMs && sm <= horizonMs { dates.insert(sm) }
                        if let em = m.endEpochMs, em > nowMs && em <= horizonMs { dates.insert(em) }
                    }
                }
            }
            let winMs = Int64(max(1, snap.examWindowHours ?? 72)) * hourMs
            for e in snap.exams ?? [] {
                if let sm = e.startEpochMs {
                    if sm > nowMs && sm <= horizonMs { dates.insert(sm) }
                    let threshold = sm - winMs
                    if threshold > nowMs && threshold <= horizonMs { dates.insert(threshold) }
                }
                if let em = e.endEpochMs, em > nowMs && em <= horizonMs {
                    dates.insert(em)
                }
            }
            if let duo = snap.duo, duo.isPaired == true {
                if let focusEnd = parseISODate(duo.focusEndAt) {
                    let ms = epochMs(focusEnd)
                    if ms > nowMs && ms <= horizonMs { dates.insert(ms) }
                }
                if let pingAt = parseISODate(duo.pingAt) {
                    let expiryMs = epochMs(pingAt.addingTimeInterval(900))
                    if expiryMs > nowMs && expiryMs <= horizonMs { dates.insert(expiryMs) }
                }
            }
        }

        let sorted = dates.sorted().prefix(40)
        var result = sorted.map { Date(timeIntervalSince1970: Double($0) / 1000.0) }
        if result.count == 1 {
            result.append(now.addingTimeInterval(30 * 60))
        }
        return result
    }
}
