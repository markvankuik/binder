import BinderCore
import SwiftUI

@main
struct BinderApp: App {
    @State private var model = AppModel()
    var body: some Scene {
        Window("Binder", id: "main") {
            RootView().environment(model).preferredColorScheme(.dark).tint(Theme.accent)
                .frame(minWidth: 1060, minHeight: 640)
        }
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Update Prices") { Task { await model.refresh() } }.keyboardShortcut("r")
            }
        }
    }
}

enum Section: String, CaseIterable, Identifiable {
    case showcase = "Showcase", library = "Library", binder = "Binders", movers = "Biggest movers", sets = "Sets", check = "To check", add = "Add cards"
    var id: Self { self }
    var icon: String {
        switch self {
        case .showcase: "sparkles"
        case .library: "square.grid.3x3"
        case .binder: "book.closed"
        case .movers: "chart.line.uptrend.xyaxis"
        case .sets: "checklist"
        case .check: "exclamationmark.circle"
        case .add: "plus.viewfinder"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var section: Section? = Section(rawValue: Launch.value("SECTION") ?? "") ?? .showcase
    @State private var selected: Card?
    @State private var binderPage: String? = Launch.value("PAGE")
    @State private var importer = ImportSession()

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $section) { s in
                Label(s.rawValue, systemImage: s.icon).badge(s == .check ? model.toCheck.count : 0).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
            .safeAreaInset(edge: .bottom) { PriceStatus().padding(12) }
        } detail: {
            Group {
                switch section ?? .showcase {
                case .showcase: ShowcaseView(selected: $selected)
                case .library: LibraryView(selected: $selected)
                case .binder: BinderView(selected: $selected, pageID: $binderPage)
                case .movers: MoversView(selected: $selected)
                case .sets: SetsView(selected: $selected)
                case .check: CheckView(selected: $selected)
                case .add: ImportView(session: importer, show: { page in binderPage = page; section = .binder })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Backdrop() }
        }
        .inspector(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let c = selected {
                CardDetail(card: c, close: { selected = nil }, showInBinder: { binderPage = c.page; section = .binder })
                    .id(c.key).inspectorColumnWidth(min: 290, ideal: 330, max: 420)
            }
        }
        .task {
            await model.refresh()
            #if SNAPSHOT
            await Snapshotter.run(model: model, importer: importer, select: { selected = $0 })
            #endif
        }
        .onChange(of: phase) { _, new in if new == .active { Task { await model.refreshIfStale() } } }
    }
}

struct PriceStatus: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if case .failed(let why) = model.status {
                Text(why).font(.caption).foregroundStyle(Theme.down).lineLimit(3, reservesSpace: true).frame(maxWidth: .infinity, alignment: .leading).help(why)
            }
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Cardmarket prices").font(.caption).foregroundStyle(.secondary)
                    Text(model.status == .checking ? "Checking…" : Day.label(model.priceDay) ?? "").font(.callout).monospacedDigit()
                }
                Spacer()
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).disabled(model.status == .checking)
                    .help("Check for new prices").accessibilityLabel("Update prices")
            }
        }
    }
}
