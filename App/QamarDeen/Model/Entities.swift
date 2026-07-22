//
//  Entities.swift
//  QamarDeen
//
//  Hand-written NSManagedObject subclasses (codegen is off in the model).
//  Stored properties are raw scalars; the typed `kind`/`method` accessors are
//  what the rest of the app should touch.
//

import CoreData
import Foundation

// MARK: - Day

@objc(Day)
public final class Day: NSManagedObject {

    @nonobjc class func fetchRequest() -> NSFetchRequest<Day> {
        NSFetchRequest<Day>(entityName: "Day")
    }

    @NSManaged var dayKey: Int64
    @NSManaged var gregorianDate: Date?
    @NSManaged var hijriDate: Date?
    @NSManaged var isModifiedHijriDate: Bool
    @NSManaged var charities: NSSet?
    @NSManaged var fast: Fast?
    @NSManaged var prayers: NSSet?
    @NSManaged var readings: NSSet?
}

extension Day {

    var prayerList: [Prayer] { (prayers as? Set<Prayer>).map(Array.init) ?? [] }
    var charityList: [Charity] { (charities as? Set<Charity>).map(Array.init) ?? [] }
    var readingList: [Reading] { (readings as? Set<Reading>).map(Array.init) ?? [] }

    /// The one non-exceptional reading for the day.
    ///
    /// The legacy model allowed several `Reading`s per day but treated exactly
    /// one — the first with `isExceptional == false` — as "today's reading";
    /// the rest are one-off passages. See `+dailyReadingForReadings:` in
    /// Legacy/Classes/Models/Reading.m.
    var dailyReading: Reading? {
        readingList.first { !$0.isExceptional }
    }

    /// Extra passages, sorted by end position the way the legacy list sorted them.
    var exceptionalReadings: [Reading] {
        readingList
            .filter(\.isExceptional)
            .sorted { lhs, rhs in
                lhs.endSurah != rhs.endSurah
                    ? lhs.endSurah < rhs.endSurah
                    : lhs.endAyah < rhs.endAyah
            }
    }

    var sortedCharities: [Charity] {
        charityList.sorted { $0.rawType < $1.rawType }
    }

    /// The recorded method for a given prayer, or `.none` if untouched.
    func method(for kind: PrayerKind) -> PrayerMethod {
        prayerList.first { $0.kind == kind }?.method ?? .none
    }

    var fastKind: FastKind {
        get { fast?.kind ?? .none }
        set {
            guard let context = managedObjectContext else { return }
            if let fast {
                fast.kind = newValue
            } else if newValue != .none {
                let created = Fast(context: context)
                created.kind = newValue
                created.day = self
            }
        }
    }
}

// MARK: - Prayer

@objc(Prayer)
public final class Prayer: NSManagedObject {

    @nonobjc class func fetchRequest() -> NSFetchRequest<Prayer> {
        NSFetchRequest<Prayer>(entityName: "Prayer")
    }

    @NSManaged var rawType: Int16
    @NSManaged var rawMethod: Int16
    @NSManaged var day: Day?
}

extension Prayer {

    var kind: PrayerKind {
        get { PrayerKind(rawValue: rawType) ?? .fajr }
        set { rawType = newValue.rawValue }
    }

    var method: PrayerMethod {
        get { PrayerMethod(rawValue: rawMethod) ?? .none }
        set { rawMethod = newValue.rawValue }
    }
}

// MARK: - Fast

@objc(Fast)
public final class Fast: NSManagedObject {

    @nonobjc class func fetchRequest() -> NSFetchRequest<Fast> {
        NSFetchRequest<Fast>(entityName: "Fast")
    }

    @NSManaged var rawType: Int16
    @NSManaged var day: Day?
}

extension Fast {

    var kind: FastKind {
        get { FastKind(rawValue: rawType) ?? .none }
        set { rawType = newValue.rawValue }
    }
}

// MARK: - Charity

@objc(Charity)
public final class Charity: NSManagedObject {

    @nonobjc class func fetchRequest() -> NSFetchRequest<Charity> {
        NSFetchRequest<Charity>(entityName: "Charity")
    }

    @NSManaged var rawType: Int16
    @NSManaged var day: Day?
}

extension Charity {

    var kind: CharityKind {
        get { CharityKind(rawValue: rawType) ?? .other }
        set { rawType = newValue.rawValue }
    }
}

// MARK: - Reading

@objc(Reading)
public final class Reading: NSManagedObject {

    @nonobjc class func fetchRequest() -> NSFetchRequest<Reading> {
        NSFetchRequest<Reading>(entityName: "Reading")
    }

    @NSManaged var startSurah: Int16
    @NSManaged var startAyah: Int16
    @NSManaged var endSurah: Int16
    @NSManaged var endAyah: Int16
    @NSManaged var isExceptional: Bool
    @NSManaged var day: Day?
}

extension Reading {

    /// How many ayahs this reading spans.
    ///
    /// Surah numbers are 1-based on disk. Ported from
    /// `+ayahDifferenceBetweenAyah:ofSurah:andAyah:ofSurah:withSurahArray:`
    /// in Legacy/Classes/Models/Reading.m, which walks the surahs *between*
    /// start and end and adds each one's full ayah count.
    var ayahCount: Int {
        Quran.shared.ayahDistance(
            fromSurah: Int(startSurah), ayah: Int(startAyah),
            toSurah: Int(endSurah), ayah: Int(endAyah)
        )
    }

    var isEmpty: Bool { startSurah == 0 && endSurah == 0 }
}
