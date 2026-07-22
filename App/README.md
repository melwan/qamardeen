# QamarDeen — modern app

A Swift 6 / SwiftUI rewrite of the 2010 Objective-C app, targeting iOS 26 with
Liquid Glass, local reminders and iCloud sync.

The three trees in this repository:

| Path | What it is |
| --- | --- |
| `Legacy/` | The shipped Objective-C app (2010–2017). Reference only — nothing builds from it. |
| `QamarDeen/` | An abandoned 2017 Swift 3 rewrite: five empty view controllers and a Core Data skeleton. Superseded by this target. |
| `App/` | This project. |

## Requirements

Xcode 26 and an iOS 26 simulator runtime **matching the SDK**. If the installed
runtime is older than the SDK, `actool` fails the build with:

```
error: No simulator runtime version from ["23A343"] available to use with iphonesimulator SDK version 23F81a
```

Install the matching runtime with:

```bash
xcodebuild -downloadPlatform iOS
```

## Architecture

```
QamarDeen/
  QamarDeenApp.swift        App entry; bootstraps the store and reminders
  Model/
    QamarDeen.xcdatamodeld  CloudKit-compatible schema (codegen off)
    Entities.swift          Hand-written NSManagedObject subclasses
    DomainTypes.swift       PrayerKind/PrayerMethod/FastKind/CharityKind
    PersistenceController.swift  NSPersistentCloudKitContainer + sync state
    DayRepository.swift     All reads and writes; day keying; de-duplication
    LegacyStoreImporter.swift    One-way import of the 2010 SQLite store
  Services/
    Quran.swift             114 surahs, ayah arithmetic
    Points.swift            Scoring, ported from BAPointCalculator.m
    HijriCalendar.swift     Umm al-Qura conversion + user offset
    ReminderScheduler.swift UserNotifications
    AppSettings.swift       Preferences (legacy keys preserved)
    BiometricLock.swift     Face ID / passcode app lock
  Design/Theme.swift        Glass cards, headers, chips
  Features/                 One file per tab, plus the shared DayTimeline
```

### Data

Core Data behind `NSPersistentCloudKitContainer`. The schema keeps the legacy
entity and attribute names so the shape is recognisable, with three changes
CloudKit requires: every attribute has a default or is optional, every
relationship is optional and has an inverse, and there are no unique
constraints.

Because CloudKit cannot enforce uniqueness, two offline devices can each create
a row for the same day. `DayRepository` detects that on read and merges them,
keeping whichever row has more recorded activity.

Days are keyed by a `yyyyMMdd` integer rather than a midnight `Date`. The old
app shipped `BADSTFix` to repair rows that had drifted an hour across a daylight
saving boundary; an integer key cannot drift, so that class of bug is gone.

### Legacy import

On first launch `LegacyStoreImporter` looks for `Documents/QamarDeen.sqlite`,
opens it **read-only** through a model rebuilt in code, and copies the rows
across. It copies rather than migrating in place, so the old file survives
untouched as a backup and the new store never inherits the legacy version
hashes. Days the old app pre-created but the user never filled in are skipped.
Anything already in the new store wins.

### Scoring

`Points` is a direct port of `BAPointCalculator.m`. The values are user-visible
history, so `PointsParityTests` pins every one of them, and `RawValueTests`
pins the enum raw values that the on-disk rows encode.

One deliberate behaviour change: the legacy `ayahDifference` could return a
negative count when handed an ayah past the end of its surah, which would
subtract from a day's score. `Quran.ayahDistance` clamps at zero.

### Localization

English and Arabic, through a String Catalog (`Localizable.xcstrings`) plus
`InfoPlist.xcstrings` for the display name and Face ID prompt. Arabic carries all
six CLDR plural categories — zero, one, two, few, many, other — which is why
counted strings are single pluralised keys rather than ternaries in Swift; a
ternary can only express two forms.

Shipping `ar` is also what makes RTL work. Forcing `\.layoutDirection` at runtime
mirrors SwiftUI's own layout but not the UIKit views behind `Form` and `List`,
which hit-test against `semanticContentAttribute` — the screen renders correctly
and is completely untappable. Declaring the localization lets iOS resolve
direction at launch through the supported path, and hit-testing follows.

Two things that need care under an Arabic locale:

- `ar_SA` defaults to the `islamic-umalqura` calendar, so `Text(date, format:)`
  renders Hijri. `Date.civilLabel` pins the Gregorian calendar, otherwise the day
  header shows the same Hijri date twice.
- Catalog keys become Swift symbols. Keys that are pure format specifiers
  (`%lld`) have no derivable name, and keys differing only in case (`Points` vs
  `points`) collide. Both are build errors, not warnings.

### Reminders

`UILocalNotification` is gone from the SDK. `ReminderScheduler` rebuilds every
pending request from settings on each change — at most nine requests, so
diffing would cost more than it saves. Prayer reminders carry actions that log
"alone" or "in congregation" straight from the lock screen.

QamarDeen does not calculate prayer times. Reminders are user-set nudges to
record, not a call to prayer.

## Testing

Swift Testing. `xcodebuild test -scheme QamarDeen` once a matching simulator
runtime is installed.

- `QuranTests` — surah tables, ayah arithmetic, range validity
- `PointsTests` — parity with the 2010 calculator; frozen raw values
- `DayRepositoryTests` — day keying (including a DST transition), and every
  logging path against an in-memory store

## Known gaps

- The app icon is a generated placeholder, not the original Bandar Raffah
  artwork.
- `Legacy/Juz.plist` (juz boundaries) is not yet used — the old app could log
  readings by juz as well as by surah.
- CloudKit needs the schema pushed to production in the CloudKit Console before
  a release build will sync.
