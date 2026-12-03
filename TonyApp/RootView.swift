import SwiftUI
import TonyAdapters
import UIKit
import TonyUIKit
import TonyDebug
import TonyPresentation
import TonyScreens
import TonyUIModels

struct RootView: View {
    let stores: AppStores?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @State private var selection = RootTab.today
    #if !DEBUG
    @State private var showsDebug = false
    #endif

    var body: some View {
        TabView(selection: $selection) {
            Tab(value: RootTab.today) {
                if let stores {
                    StoreView(now: stores.now, dataModel: { TodayViewModel(store: stores.today, context: $0) }, content: TodayScreen.init)
                } else {
                    unavailable
                }
            } label: {
                Label("Today", systemImage: "sun.max")
            }
            Tab(value: RootTab.tasks) {
                if let stores {
                    StoreView(now: stores.now, dataModel: stores.tasks.dataModel, content: TasksScreen.init)
                        .floatingButton(add)
                } else {
                    unavailable
                }
            } label: {
                Label("Tasks", systemImage: "list.bullet")
            }
            Tab(value: RootTab.you) {
                if let stores {
                    StoreView(now: stores.now, dataModel: { YouViewModel(store: stores.you, context: $0) }, content: YouScreen.init)
                        .floatingButton(add)
                } else {
                    unavailable
                }
            } label: {
                Label("You", systemImage: "person")
            }
            #if DEBUG
            Tab(value: RootTab.debug) {
                if let stores {
                    stores.debugRoot
                        .floatingButton(add)
                } else {
                    unavailable
                }
            } label: {
                Label { Text(verbatim: "Debug") } icon: { Image(systemName: "ladybug") }
            }
            #endif
        }
        #if !DEBUG
        .onShake { showsDebug = true }
        .sheet(isPresented: $showsDebug) {
            stores?.debugRoot
        }
        #endif
        .task {
            guard let stores else { return }
            await stores.today.followPlans()
        }
        .task {
            guard let stores else { return }
            await stores.notifications.follow()
        }
        .sheet(isPresented: Binding(get: { permission?.isPresented ?? false }, set: { if !$0 { permission?.dismiss.execute() } })) {
            if let stores {
                StoreView(now: stores.now, dataModel: { PermissionViewModel(store: stores.permissions, context: $0) }, content: PermissionScreen.init)
            }
        }
        .onChange(of: scenePhase) {
            guard let stores else { return }
            switch scenePhase {
            case .active: Task { await stores.today.load() }
            case .background: Task { await BackgroundRefresh.submit(after: stores.now()) }
            default: break
            }
        }
        // Midnight: a new day gets its plan, or yesterday's list.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            guard let stores else { return }
            Task { await stores.today.load() }
        }
    }

    /// The permission sheet, shown above every tab while the permission manager asks.
    private var permission: PermissionViewModel? {
        stores.map { PermissionViewModel(store: $0.permissions, context: PresentationContext(now: $0.now(), calendar: calendar, locale: locale)) }
    }

    /// The + of the other tabs adds a task on Tasks; Today has its own, with a menu.
    private var add: ButtonDataModel {
        ButtonDataModel(title: String(localized: "Add a task"), systemImage: "plus", action: Action(id: "addTask") { _ in addTask() })
    }

    private func addTask() {
        guard let stores else { return }
        selection = .tasks
        stores.tasks.send(.addTapped(id: UUID(), stepID: UUID(), now: stores.now()))
    }

    private var unavailable: some View {
        ContentUnavailableView("Your tasks could not be opened", systemImage: "exclamationmark.triangle")
    }
}

enum RootTab: Hashable {
    case today
    case tasks
    case you
    case debug
}

/// Draws a store's data model, and draws it again whenever the store's state changes.
struct StoreView<DataModel, Content: View>: View {
    let now: @Sendable () -> Date
    let dataModel: @MainActor (PresentationContext) -> DataModel
    let content: (DataModel) -> Content
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        content(dataModel(PresentationContext(now: now(), calendar: calendar, locale: locale)))
    }
}
