import Foundation

extension DayContext {
    public init(
        routine: Routine,
        busyIntervals: [DateInterval],
        status: DayStatus,
        conditions: DayConditions,
        day: Date,
        calendar: Calendar
    ) {
        let startOfDay = calendar.startOfDay(for: day)
        let dayInterval = calendar.dateInterval(of: .day, for: day) ?? DateInterval(start: startOfDay, duration: 86_400)
        let weekday = calendar.localeWeekday(of: startOfDay)
        let isOfficeDay = routine.officeDays.contains(weekday)
        let isWorkingDay = isOfficeDay || routine.homeDays.contains(weekday)

        let location: Location =
            if status == .travelling { .away } else if isOfficeDay { .office } else { .home }
        let windowStarts = Self.windowStarts(routine: routine, dayInterval: dayInterval, calendar: calendar)
        let lunch = isWorkingDay ? Self.lunch(routine: routine, windowStarts: windowStarts, dayInterval: dayInterval, calendar: calendar) : nil

        func freeBlocks(from start: Date, to end: Date) -> [Block] {
            let innerStarts = (windowStarts.map(\.start) + [lunch?.start, lunch?.end].compactMap { $0 }).filter { $0 > start && $0 < end }
            let cuts = [start] + innerStarts.sorted() + [end]
            return zip(cuts, cuts.dropFirst())
                .filter { $0 < $1 }
                .map { blockStart, blockEnd in
                    let window = Self.window(at: blockStart, in: windowStarts)
                    let isLunch = lunch.map { $0.start <= blockStart && blockStart < $0.end } ?? false
                    let availability: Availability = isWorkingDay && window == .workday && !isLunch ? .partiallyAvailable : .free
                    return Block(
                        interval: DateInterval(start: blockStart, end: blockEnd),
                        location: location,
                        availability: availability,
                        window: window
                    )
                }
        }

        var blocks: [Block] = []
        var cursor = dayInterval.start
        for busy in Self.busyBlocks(busyIntervals, in: dayInterval) {
            blocks += freeBlocks(from: cursor, to: busy.interval.start)
            blocks.append(
                Block(
                    interval: busy.interval,
                    location: location,
                    availability: .busy,
                    window: Self.window(at: busy.interval.start, in: windowStarts),
                    eventCount: busy.eventCount
                )
            )
            cursor = busy.interval.end
        }
        blocks += freeBlocks(from: cursor, to: dayInterval.end)

        self.init(blocks: blocks, conditions: conditions)
    }

    private typealias BusyBlock = (interval: DateInterval, eventCount: Int)
    private typealias WindowStart = (start: Date, window: Window)

    /// Each event is its own block; only events that overlap share one.
    private static func busyBlocks(_ busyIntervals: [DateInterval], in dayInterval: DateInterval) -> [BusyBlock] {
        busyIntervals
            .compactMap { $0.intersection(with: dayInterval) }
            .filter { $0.duration > 0 }
            .sorted { $0.start < $1.start }
            .reduce(into: [BusyBlock]()) { blocks, interval in
                guard let last = blocks.last, interval.start < last.interval.end else {
                    blocks.append((interval, 1))
                    return
                }
                let end = max(last.interval.end, interval.end)
                blocks[blocks.count - 1] = (DateInterval(start: last.interval.start, end: end), last.eventCount + 1)
            }
    }

    private static func time(_ components: DateComponents, on dayInterval: DateInterval, calendar: Calendar) -> Date {
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: dayInterval.start)
        return min(max(date ?? dayInterval.start, dayInterval.start), dayInterval.end)
    }

    private static func windowStarts(routine: Routine, dayInterval: DateInterval, calendar: Calendar) -> [WindowStart] {
        let wake = time(routine.wakeTime, on: dayInterval, calendar: calendar)
        let workStart = max(time(routine.workStart, on: dayInterval, calendar: calendar), wake)
        let workEnd = max(time(routine.workEnd, on: dayInterval, calendar: calendar), workStart)
        let bedtime = time(routine.bedtime, on: dayInterval, calendar: calendar)
        // A bedtime after midnight belongs to the next day, so the evening runs to the end of this one.
        let nightStart = bedtime > workEnd ? bedtime : dayInterval.end

        return [
            (dayInterval.start, .night),
            (wake, .morning),
            (workStart, .workday),
            (workEnd, .evening),
            (nightStart, .night),
        ]
    }

    /// The routine's lunch break, cut to the workday; nil when none of it falls inside.
    private static func lunch(routine: Routine, windowStarts: [WindowStart], dayInterval: DateInterval, calendar: Calendar) -> DateInterval? {
        guard
            let workStart = windowStarts.first(where: { $0.window == .workday })?.start,
            let workEnd = windowStarts.first(where: { $0.window == .evening })?.start
        else {
            return nil
        }
        let start = max(time(routine.lunchStart, on: dayInterval, calendar: calendar), workStart)
        let end = min(time(routine.lunchEnd, on: dayInterval, calendar: calendar), workEnd)
        return start < end ? DateInterval(start: start, end: end) : nil
    }

    private static func window(at date: Date, in windowStarts: [WindowStart]) -> Window {
        windowStarts.last { $0.start <= date }?.window ?? .night
    }
}
