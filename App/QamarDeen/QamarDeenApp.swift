//
//  QamarDeenApp.swift
//  QamarDeen
//
//  Islamic activity tracker. Originally published by Batoul Apps in 2010.
//

import CoreData
import SwiftUI
import UserNotifications

@main
struct QamarDeenApp: App {

    @State private var persistence = PersistenceController.shared
    @State private var settings = AppSettings()

    /// Held for the app's lifetime — `UNUserNotificationCenter.delegate` is a
    /// weak reference, so a locally-scoped responder would be deallocated
    /// before the first notification arrives.
    private let notificationResponder = NotificationResponder()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.managedObjectContext, persistence.viewContext)
                .environment(persistence)
                .environment(settings)
                .task { await bootstrap() }
        }
    }

    /// One-time work that has to happen after the store is up but before the
    /// user can meaningfully interact: import the pre-Swift database and
    /// re-arm reminders (pending requests are lost when the app is reinstalled).
    private func bootstrap() async {
        UNUserNotificationCenter.current().delegate = notificationResponder
        await persistence.importLegacyStoreIfNeeded()
        await ReminderScheduler.shared.refresh(with: settings)
    }
}
