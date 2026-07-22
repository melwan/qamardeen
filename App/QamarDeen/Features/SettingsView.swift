//
//  SettingsView.swift
//  QamarDeen
//

import SwiftUI

struct SettingsView: View {

    @Environment(AppSettings.self) private var settings
    @Environment(PersistenceController.self) private var persistence
    @Environment(ReminderScheduler.self) private var reminders

    var body: some View {
        @Bindable var settings = settings

        NavigationStack {
            Form {
                trackingSection(settings: $settings)
                remindersSection(settings: $settings)
                calendarSection(settings: $settings)
                quranSection(settings: $settings)
                syncSection
                aboutSection
            }
            .navigationTitle("Settings")
            .task { await reminders.refreshAuthorization() }
            .onChange(of: settings.remindersEnabled) { _, _ in rescheduleReminders() }
            .onChange(of: settings.prayerRemindersEnabled) { _, _ in rescheduleReminders() }
            .onChange(of: settings.dailyReviewEnabled) { _, _ in rescheduleReminders() }
            .onChange(of: settings.fastingRemindersEnabled) { _, _ in rescheduleReminders() }
            .onChange(of: settings.dailyReviewHour) { _, _ in rescheduleReminders() }
            .onChange(of: settings.dailyReviewMinute) { _, _ in rescheduleReminders() }
        }
    }

    // MARK: - Sections

    private func trackingSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle("Track Shuruq", isOn: settings.showsShuruq)
            Toggle("Hide gender-specific options", isOn: settings.isMale)
            Toggle("Arabic names", isOn: settings.arabicMode)
        } header: {
            Text("Tracking")
        } footer: {
            Text("Shuruq adds the sunrise prayer as its own column. Arabic names shows surahs and Hijri months in Arabic. The interface follows your device language.")
        }
    }

    private func remindersSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle("Reminders", isOn: settings.remindersEnabled)

            if settings.wrappedValue.remindersEnabled {
                if reminders.authorization == .denied {
                    Label("Notifications are turned off in iOS Settings", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                Toggle("Prayer times", isOn: settings.prayerRemindersEnabled)
                Toggle("Recommended fasting days", isOn: settings.fastingRemindersEnabled)
                Toggle("Evening review", isOn: settings.dailyReviewEnabled)

                if settings.wrappedValue.dailyReviewEnabled {
                    DatePicker(
                        "Review at",
                        selection: Binding(
                            get: {
                                Calendar.current.date(
                                    from: DateComponents(
                                        hour: settings.wrappedValue.dailyReviewHour,
                                        minute: settings.wrappedValue.dailyReviewMinute
                                    )
                                ) ?? .now
                            },
                            set: { newValue in
                                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                                settings.wrappedValue.dailyReviewHour = parts.hour ?? 21
                                settings.wrappedValue.dailyReviewMinute = parts.minute ?? 0
                            }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                }

                if settings.wrappedValue.prayerRemindersEnabled {
                    NavigationLink {
                        PrayerReminderTimesView()
                    } label: {
                        LabeledContent("Prayer reminder times") {
                            // Formatted, not interpolated into a literal: a bare
                            // "\(count)" becomes the catalog key "%lld", which
                            // has no translatable content and no valid symbol.
                            Text(settings.wrappedValue.visiblePrayers.count, format: .number)
                        }
                    }
                }
            }
        } header: {
            Text("Reminders")
        } footer: {
            if reminders.scheduledCount > 0 {
                Text("\(reminders.scheduledCount) reminders scheduled.")
            }
        }
    }

    private func calendarSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker("Hijri adjustment", selection: settings.hijriOffset) {
                ForEach(-2...2, id: \.self) { offset in
                    // "Ahead"/"Behind" rather than a signed number: "+2 days"
                    // and "-2 days" differ only by a character that carries no
                    // meaning in Arabic word order, and the two keys collide
                    // during symbol generation anyway.
                    Group {
                        if offset == 0 {
                            Text("None")
                        } else if offset > 0 {
                            Text("Ahead by \(offset) days")
                        } else {
                            Text("Behind by \(-offset) days")
                        }
                    }
                    .tag(offset)
                }
            }

            LabeledContent("Today") {
                Text(HijriCalendar.formatted(
                    .now,
                    offset: settings.wrappedValue.hijriOffset,
                    arabic: settings.wrappedValue.usesArabicNames
                ))
            }
        } header: {
            Text("Calendar")
        } footer: {
            Text("Calculated Hijri dates can differ from local moon sighting by a day. Adjust to match your community.")
        }
    }

    private func quranSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker("Open readings in", selection: settings.quranApp) {
                ForEach(AppSettings.QuranApp.allCases) { app in
                    Text(app.name).tag(app)
                }
            }
        } header: {
            Text("Quran")
        } footer: {
            Text("Tapping a recorded reading opens that position in the chosen app, if it is installed.")
        }
    }

    private var syncSection: some View {
        Section {
            LabeledContent("iCloud") {
                switch persistence.syncState {
                case .idle:
                    Text("Ready").foregroundStyle(.secondary)
                case .syncing:
                    HStack(spacing: 6) {
                        SwiftUI.ProgressView().controlSize(.small)
                        Text("Syncing").foregroundStyle(.secondary)
                    }
                case .succeeded(let date):
                    Text(date, format: .relative(presentation: .named))
                        .foregroundStyle(.secondary)
                case .unavailable:
                    Text("Signed out").foregroundStyle(.orange)
                case .failed:
                    Text("Error").foregroundStyle(.red)
                }
            }

            if case .failed(let message) = persistence.syncState {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("Your history syncs privately through your own iCloud account. Nothing is sent to Batoul Apps.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: Bundle.main.appVersion)
            Link("Source on GitHub", destination: URL(string: "https://github.com/batoulapps/QamarDeen")!)
        } header: {
            Text("About")
        } footer: {
            Text("Originally published by Batoul Apps in 2010, designed by Bandar Raffah. Open source under the terms in LICENSE.")
        }
    }

    private func rescheduleReminders() {
        Task {
            if settings.remindersEnabled, reminders.authorization == .notDetermined {
                await reminders.requestAuthorization()
            }
            await reminders.refresh(with: settings)
        }
    }
}

// MARK: - Per-prayer reminder times

private struct PrayerReminderTimesView: View {

    @Environment(AppSettings.self) private var settings
    @Environment(ReminderScheduler.self) private var reminders

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                ForEach(settings.visiblePrayers) { kind in
                    DatePicker(
                        selection: binding(for: kind, settings: settings),
                        displayedComponents: .hourAndMinute
                    ) {
                        Label { Text(kind.name) } icon: { Image(systemName: kind.symbol) }
                    }
                }
            } footer: {
                Text("QamarDeen does not calculate prayer times. Set each reminder to roughly when you pray — it is a nudge to record, not a call to prayer.")
            }
        }
        .navigationTitle("Reminder times")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            Task { await reminders.refresh(with: settings) }
        }
    }

    private func binding(for kind: PrayerKind, settings: AppSettings) -> Binding<Date> {
        Binding(
            get: {
                let minutes = settings.prayerReminderMinutes[kind] ?? kind.defaultReminderHour * 60
                return Calendar.current.date(
                    from: DateComponents(hour: minutes / 60, minute: minutes % 60)
                ) ?? .now
            },
            set: { newValue in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                settings.prayerReminderMinutes[kind] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

// MARK: - Version

extension Bundle {

    var appVersion: String {
        let short = infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))".bidiIsolated
    }
}
