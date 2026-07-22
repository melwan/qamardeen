//
//  AppSettings.swift
//  QamarDeen
//
//  User preferences. Keys are kept identical to the Objective-C app's
//  Settings.plist so an upgrading user keeps their configuration.
//

import Observation
import SwiftUI

@MainActor
@Observable
final class AppSettings {

    /// Which Quran app the reading row hands off to.
    enum QuranApp: Int, CaseIterable, Identifiable {
        case quranReader = 1
        case iQuran = 2
        case mushaf = 3
        case none = 0

        var id: Int { rawValue }

        var name: LocalizedStringResource {
            switch self {
            case .quranReader:  "Quran Reader"
            case .iQuran:       "iQuran"
            case .mushaf:       "Al Mus'haf"
            case .none:         "None"
            }
        }

        /// Deep link into the chosen app at a given position, as built by
        /// `BAQuranViewController.m`.
        func url(surah: Int, ayah: Int) -> URL? {
            switch self {
            case .quranReader:  URL(string: "quranreader://sura=\(surah)&ayah=\(ayah)")
            case .iQuran:       URL(string: "iquran://\(surah):\(ayah)")
            case .mushaf:       URL(string: "mushaf://?sura=\(surah)&ayah=\(ayah)")
            case .none:         nil
            }
        }
    }

    // MARK: - Stored preferences

    var isMale: Bool { didSet { defaults.set(isMale, forKey: Keys.isMale) } }
    var showsShuruq: Bool { didSet { defaults.set(showsShuruq, forKey: Keys.isSevenDays) } }
    var arabicMode: Bool { didSet { defaults.set(arabicMode, forKey: Keys.arabicMode) } }

    /// Whether surah and Hijri month names should be shown in Arabic.
    ///
    /// Running the app in Arabic implies it, so the stored toggle only has to
    /// carry the other case: someone using an English interface who still wants
    /// the names in Arabic. Reading the *resolved* bundle language rather than
    /// `Locale.current` matters — a device set to a language the app does not
    /// ship falls back to English, and the names should follow the interface
    /// the user is actually looking at.
    var usesArabicNames: Bool {
        arabicMode || Self.interfaceLanguageIsArabic
    }

    static var interfaceLanguageIsArabic: Bool {
        Bundle.main.preferredLocalizations.first?.hasPrefix("ar") ?? false
    }
    var quranApp: QuranApp { didSet { defaults.set(quranApp.rawValue, forKey: Keys.quranApp) } }
    var requiresAuthentication: Bool { didSet { defaults.set(requiresAuthentication, forKey: Keys.protectionEnabled) } }
    var hijriOffset: Int {
        didSet {
            defaults.set(hijriOffset, forKey: Keys.hijriOffset)
            HijriCalendar.offset = hijriOffset
        }
    }

    // Reminders
    var remindersEnabled: Bool { didSet { defaults.set(remindersEnabled, forKey: Keys.remindersEnabled) } }
    var prayerRemindersEnabled: Bool { didSet { defaults.set(prayerRemindersEnabled, forKey: Keys.prayerReminders) } }
    var dailyReviewEnabled: Bool { didSet { defaults.set(dailyReviewEnabled, forKey: Keys.dailyReview) } }
    var dailyReviewHour: Int { didSet { defaults.set(dailyReviewHour, forKey: Keys.dailyReviewHour) } }
    var dailyReviewMinute: Int { didSet { defaults.set(dailyReviewMinute, forKey: Keys.dailyReviewMinute) } }
    var fastingRemindersEnabled: Bool { didSet { defaults.set(fastingRemindersEnabled, forKey: Keys.fastingReminders) } }

    /// Prayer reminder times, minutes-from-midnight keyed by prayer.
    var prayerReminderMinutes: [PrayerKind: Int] {
        didSet {
            let encoded = prayerReminderMinutes.reduce(into: [String: Int]()) { result, entry in
                result[String(entry.key.rawValue)] = entry.value
            }
            defaults.set(encoded, forKey: Keys.prayerReminderTimes)
        }
    }

    /// Prayers visible in the grid, honouring the Shuruq preference.
    var visiblePrayers: [PrayerKind] {
        PrayerKind.allCases.filter { showsShuruq || $0 != .shuruq }
    }

    /// Methods offered in the picker, honouring the gender preference.
    func availableMethods(for kind: PrayerKind) -> [PrayerMethod] {
        PrayerMethod.allCases.filter { method in
            guard kind.allows(method) else { return false }
            guard !method.isGenderSpecific || !isMale else { return false }
            return true
        }
    }

    // MARK: - Init

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        Self.registerDefaults(in: defaults)

        isMale = defaults.bool(forKey: Keys.isMale)
        showsShuruq = defaults.bool(forKey: Keys.isSevenDays)
        arabicMode = defaults.bool(forKey: Keys.arabicMode)
        quranApp = QuranApp(rawValue: defaults.integer(forKey: Keys.quranApp)) ?? .quranReader
        requiresAuthentication = defaults.bool(forKey: Keys.protectionEnabled)
        hijriOffset = defaults.integer(forKey: Keys.hijriOffset)

        remindersEnabled = defaults.bool(forKey: Keys.remindersEnabled)
        prayerRemindersEnabled = defaults.bool(forKey: Keys.prayerReminders)
        dailyReviewEnabled = defaults.bool(forKey: Keys.dailyReview)
        dailyReviewHour = defaults.integer(forKey: Keys.dailyReviewHour)
        dailyReviewMinute = defaults.integer(forKey: Keys.dailyReviewMinute)
        fastingRemindersEnabled = defaults.bool(forKey: Keys.fastingReminders)

        let stored = defaults.dictionary(forKey: Keys.prayerReminderTimes) as? [String: Int] ?? [:]
        prayerReminderMinutes = PrayerKind.allCases.reduce(into: [:]) { result, kind in
            result[kind] = stored[String(kind.rawValue)] ?? kind.defaultReminderHour * 60
        }

        HijriCalendar.offset = hijriOffset
    }

    private static func registerDefaults(in defaults: UserDefaults) {
        defaults.register(defaults: [
            Keys.isMale: true,
            Keys.isSevenDays: false,
            Keys.arabicMode: false,
            Keys.quranApp: QuranApp.quranReader.rawValue,
            Keys.protectionEnabled: false,
            Keys.hijriOffset: 0,
            Keys.remindersEnabled: false,
            Keys.prayerReminders: true,
            Keys.dailyReview: true,
            Keys.dailyReviewHour: 21,
            Keys.dailyReviewMinute: 0,
            Keys.fastingReminders: false,
        ])
    }

    private enum Keys {
        // Carried over verbatim from the legacy Settings.plist.
        static let isMale = "IsMale"
        static let isSevenDays = "IsSevenDays"
        static let arabicMode = "ArabicMode"
        static let quranApp = "QuranApp"
        static let protectionEnabled = "ProtectionEnabled"

        // New in this version.
        static let hijriOffset = "HijriOffset"
        static let remindersEnabled = "RemindersEnabled"
        static let prayerReminders = "PrayerRemindersEnabled"
        static let prayerReminderTimes = "PrayerReminderTimes"
        static let dailyReview = "DailyReviewEnabled"
        static let dailyReviewHour = "DailyReviewHour"
        static let dailyReviewMinute = "DailyReviewMinute"
        static let fastingReminders = "FastingRemindersEnabled"
    }
}
