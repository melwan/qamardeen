//
//  DayRepository.swift
//  QamarDeen
//
//  Fetching and mutating `Day` rows. Every write goes through here so that
//  day-keying, de-duplication and saving stay in one place.
//

import CoreData
import Foundation
import OSLog

enum DayRepository {

    private static let logger = Logger(subsystem: "com.batoulapps.QamarDeen", category: "days")

    // MARK: - Day keys

    /// A day identified as `yyyyMMdd` in the user's current calendar.
    ///
    /// The 2010 app keyed days by a midnight `NSDate`, which is why it shipped
    /// `BADSTFix` to clean up rows that had drifted an hour across a daylight
    /// saving boundary. An integer key can't drift, so that whole class of bug
    /// goes away.
    static func key(for date: Date, calendar: Calendar = .current) -> Int64 {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return Int64(year * 10_000 + month * 100 + day)
    }

    static func date(fromKey key: Int64, calendar: Calendar = .current) -> Date? {
        var parts = DateComponents()
        parts.year = Int(key / 10_000)
        parts.month = Int((key / 100) % 100)
        parts.day = Int(key % 100)
        return calendar.date(from: parts)
    }

    // MARK: - Fetching

    /// The `Day` for a date, creating it on first write.
    ///
    /// Pass `createIfNeeded: false` from read paths so that merely scrolling
    /// the calendar doesn't litter the store (and CloudKit) with empty rows.
    @discardableResult
    static func day(
        for date: Date,
        in context: NSManagedObjectContext,
        createIfNeeded: Bool = false,
        calendar: Calendar = .current
    ) -> Day? {
        let dayKey = key(for: date, calendar: calendar)

        let request = Day.fetchRequest()
        request.predicate = NSPredicate(format: "dayKey == %lld", dayKey)
        request.fetchLimit = 2   // 2, so we can notice a CloudKit duplicate

        let matches = (try? context.fetch(request)) ?? []

        if matches.count > 1 {
            return merge(matches, in: context)
        }
        if let existing = matches.first {
            return existing
        }
        guard createIfNeeded else { return nil }

        let created = Day(context: context)
        created.dayKey = dayKey
        created.gregorianDate = calendar.startOfDay(for: date)
        created.hijriDate = HijriCalendar.hijriDate(for: date)
        created.isModifiedHijriDate = false
        return created
    }

    /// Every day with data in a closed date range, keyed for quick lookup.
    static func days(
        from start: Date,
        to end: Date,
        in context: NSManagedObjectContext,
        calendar: Calendar = .current
    ) -> [Int64: Day] {
        let request = Day.fetchRequest()
        request.predicate = NSPredicate(
            format: "dayKey >= %lld AND dayKey <= %lld",
            key(for: start, calendar: calendar),
            key(for: end, calendar: calendar)
        )
        request.sortDescriptors = [NSSortDescriptor(key: "dayKey", ascending: true)]
        request.relationshipKeyPathsForPrefetching = ["prayers", "readings", "charities", "fast"]

        let fetched = (try? context.fetch(request)) ?? []
        return Dictionary(fetched.map { ($0.dayKey, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - De-duplication

    /// Folds duplicate rows for the same day into one.
    ///
    /// CloudKit has no unique constraints, so two devices that log the same day
    /// while offline each create their own `Day`. Whichever has more recorded
    /// activity wins and absorbs the others' children.
    @discardableResult
    private static func merge(_ duplicates: [Day], in context: NSManagedObjectContext) -> Day? {
        guard let winner = duplicates.max(by: { $0.totalPoints < $1.totalPoints }) else { return nil }

        for loser in duplicates where loser !== winner {
            for prayer in loser.prayerList where winner.method(for: prayer.kind) == .none {
                prayer.day = winner
            }
            for reading in loser.readingList {
                reading.day = winner
            }
            for charity in loser.charityList {
                charity.day = winner
            }
            if winner.fast == nil, let fast = loser.fast {
                fast.day = winner
            }
            context.delete(loser)
        }

        logger.info("Merged \(duplicates.count) duplicate rows for day \(winner.dayKey)")
        return winner
    }

    // MARK: - Mutations

    static func setPrayer(
        _ method: PrayerMethod,
        kind: PrayerKind,
        on date: Date,
        in context: NSManagedObjectContext
    ) {
        guard let day = day(for: date, in: context, createIfNeeded: true) else { return }

        if let existing = day.prayerList.first(where: { $0.kind == kind }) {
            if method == .none {
                context.delete(existing)
            } else {
                existing.method = method
            }
            return
        }

        guard method != .none else { return }
        let prayer = Prayer(context: context)
        prayer.kind = kind
        prayer.method = method
        prayer.day = day
    }

    static func setFast(_ fastKind: FastKind, on date: Date, in context: NSManagedObjectContext) {
        guard let day = day(for: date, in: context, createIfNeeded: fastKind != .none) else { return }

        if fastKind == .none {
            if let fast = day.fast { context.delete(fast) }
        } else {
            day.fastKind = fastKind
        }
    }

    static func addCharity(_ charityKind: CharityKind, on date: Date, in context: NSManagedObjectContext) {
        guard let day = day(for: date, in: context, createIfNeeded: true) else { return }
        let charity = Charity(context: context)
        charity.kind = charityKind
        charity.day = day
    }

    static func removeCharity(_ charity: Charity, in context: NSManagedObjectContext) {
        context.delete(charity)
    }

    /// Records the day's main reading, replacing whatever was there.
    static func setDailyReading(
        _ range: AyahRange?,
        on date: Date,
        in context: NSManagedObjectContext
    ) {
        guard let day = day(for: date, in: context, createIfNeeded: range != nil) else { return }

        guard let range else {
            if let existing = day.dailyReading { context.delete(existing) }
            return
        }

        let reading = day.dailyReading ?? {
            let new = Reading(context: context)
            new.isExceptional = false
            new.day = day
            return new
        }()

        reading.startSurah = Int16(range.startSurah)
        reading.startAyah = Int16(range.startAyah)
        reading.endSurah = Int16(range.endSurah)
        reading.endAyah = Int16(range.endAyah)
    }

    /// Adds a one-off passage alongside the day's main reading.
    static func addExceptionalReading(
        _ range: AyahRange,
        on date: Date,
        in context: NSManagedObjectContext
    ) {
        guard let day = day(for: date, in: context, createIfNeeded: true) else { return }

        let reading = Reading(context: context)
        reading.isExceptional = true
        reading.startSurah = Int16(range.startSurah)
        reading.startAyah = Int16(range.startAyah)
        reading.endSurah = Int16(range.endSurah)
        reading.endAyah = Int16(range.endAyah)
        reading.day = day
    }

    /// Where the previous day's reading finished, so the next one can pick up
    /// from there — the single most-used affordance in the old Quran tab.
    static func lastReadingPosition(
        before date: Date,
        in context: NSManagedObjectContext,
        calendar: Calendar = .current
    ) -> (surah: Int, ayah: Int)? {
        let request = Day.fetchRequest()
        request.predicate = NSPredicate(
            format: "dayKey < %lld AND readings.@count > 0",
            key(for: date, calendar: calendar)
        )
        request.sortDescriptors = [NSSortDescriptor(key: "dayKey", ascending: false)]
        request.fetchLimit = 20

        let candidates = (try? context.fetch(request)) ?? []
        for day in candidates {
            if let reading = day.dailyReading, !reading.isEmpty {
                return (Int(reading.endSurah), Int(reading.endAyah))
            }
        }
        return nil
    }
}
