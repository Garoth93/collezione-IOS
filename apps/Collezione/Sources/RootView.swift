import SwiftUI
import CollezioneCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @State private var cloud = CloudBackupService.shared

    var body: some View {
        @Bindable var model = model
        @Bindable var cloud = cloud
        TabView(selection: $model.tab) {
            Tab("Collezione", systemImage: "square.grid.2x2.fill", value: AppTab.collection) {
                NavigationStack(path: $model.path) { CollectionView().routes() }
            }
            Tab("Serie", systemImage: "books.vertical.fill", value: AppTab.series) {
                NavigationStack { SeriesListView().routes() }
            }
            Tab("Desideri", systemImage: "heart.fill", value: AppTab.wishes) {
                NavigationStack { WishesView().routes() }
            }
            Tab("Statistiche", systemImage: "chart.bar.xaxis", value: AppTab.stats) {
                NavigationStack { StatsView().routes() }
            }
            Tab("Altro", systemImage: "ellipsis.circle.fill", value: AppTab.more) {
                NavigationStack { MoreView().routes() }
            }
        }
        .sheet(item: $model.sheet, onDismiss: { model.cleanupOrphanPhotos() }) { s in
            Group {
                switch s {
                case .scan: ScanView()
                case .search(let c): OnlineSearchView(choice: c)
                case .editor(let d): ItemEditorView(draft: d, isNew: model.data.item(d.item.id) == nil)
                case .bulk(let id): BulkVolumesView(seriesID: id)
                case .importer(let t): ImportView(initialText: t)
                case .prompt: PromptView()
                case .extract(let ids): ExtractView(ids: ids)
                }
            }
            .environment(\.m3, m3)
            .overlay(alignment: .top) { ToastOverlay() }
            .errorAlert(active: true)
        }
        .sheet(isPresented: $cloud.offerRestore) { CloudRestoreView(firstLaunch: true) }
        .errorAlert(active: model.sheet == nil)
        .overlay(alignment: .top) { if model.sheet == nil { ToastOverlay() } }
    }
}

struct ToastOverlay: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let toast = model.toast {
                ToastView(toast: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { model.toast = nil }
            }
        }
        .animation(.m3Spatial, value: model.toast)
    }
}

private struct ErrorAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    /// Only the screen in front can show an alert.
    let active: Bool

    func body(content: Content) -> some View {
        content.alert("Attenzione", isPresented: Binding(get: { active && model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}

extension View {
    func errorAlert(active: Bool) -> some View { modifier(ErrorAlert(active: active)) }

    /// Destinations shared by all the tabs.
    func routes() -> some View {
        navigationDestination(for: Route.self) { r in
            switch r {
            case .item(let id): ItemDetailView(id: id)
            case .series(let id): SeriesDetailView(id: id)
            }
        }
    }
}

extension AppSheet {
    /// Every way to add pieces, for the FAB menu.
    @MainActor static func insertActions(_ model: AppModel, status: ItemStatus = .owned) -> [FABMenu.Action] {
        var out: [FABMenu.Action] = []
        if status == .owned {
            out.append(.init(title: "Importa da foto", icon: "sparkles") { model.sheet = .prompt })
            if model.data.categories.contains(where: \.features.series) { out.append(.init(title: "Raffica di volumi", icon: "square.stack.3d.up.fill") { model.sheet = .bulk(nil) }) }
        }
        out.append(.init(title: "A mano", icon: "square.and.pencil") { if let d = model.newDraft(status: status) { model.sheet = .editor(d) } })
        if model.data.categories.contains(where: \.features.online) { out.append(.init(title: "Cerca online", icon: "magnifyingglass") { model.sheet = .search(model.choice) }) }
        if status == .owned { out.append(.init(title: "Scansiona", icon: "barcode.viewfinder") { model.sheet = .scan }) }
        return out
    }
}
