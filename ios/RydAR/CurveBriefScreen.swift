import SwiftUI
import UniformTypeIdentifiers

/// Screen 1, Curve Brief. Pick a saved route, import a GPX file, or open the demo route, and see the bends
/// on it ranked by BendAhead. Everything is read from the curve data on this iPhone, so it works in
/// airplane mode. "Use this brief" hands the brief to the next trip; the trip itself starts from Home, as
/// every trip does, and its warnings are the v2 warnings.
struct CurveBriefScreen: View {
    let store: any CurveStore
    @ObservedObject var trip: TripScreenBridge
    @StateObject private var library = RouteLibrary.shared
    @AppStorage(BriefSettingsStore.cruiseKey) private var cruiseMPH = BendAhead.Settings.defaultCruiseMPH
    @Environment(\.dismiss) private var dismiss
    @State private var route: RouteTrack?
    @State private var savedRouteID: String?
    @State private var brief: CurveBrief?
    @State private var working = false
    @State private var importing = false
    @State private var showsRouteHelp = false
    @State private var importMessage: String?
    @State private var computation = BriefComputationGeneration()
    @State private var workTask: Task<Void, Never>?

    private static let gpxTypes: [UTType] = [UTType(filenameExtension: "gpx", conformingTo: .xml), .xml].compactMap { $0 }

    var body: some View {
        List {
            Section {
                Text(BriefCopy.downloadLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("briefDownloadLine")
            }
            .listRowBackground(Color.clear)

            routeSection

            if route != nil {
                Section {
                    Stepper(value: $cruiseMPH, in: BendAhead.Settings.cruiseRange, step: 5) {
                        LabeledContent(String(localized: "Cruise speed"), value: BriefCopy.speed(cruiseMPH))
                    }
                    .accessibilityIdentifier("briefCruise")
                } footer: {
                    Text(BriefCopy.assumptions)
                }
            }

            if working {
                Section {
                    HStack {
                        ProgressView()
                        Text(String(localized: "Reading the route…"))
                    }
                }
            } else if let brief {
                results(brief)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(String(localized: "Curve Brief"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.gpxTypes) { result in
            switch result {
            case .success(let url):
                do {
                    let imported = try library.importFile(at: url)
                    open(imported.1, savedID: imported.0.id)
                } catch {
                    failImport(error)
                }
            case .failure:
                failImport(RouteImportError.unreadable)
            }
        }
        .onAppear {
            if let route, brief == nil, !working { compute(route) }
        }
        .onDisappear { cancelComputation() }
        .onChange(of: cruiseMPH) { _, _ in
            if let route { compute(route) }
        }
        .rydarBottomBar {
            if let brief, !working {
                Button {
                    trip.brief = brief
                    trip.briefSourceRouteID = savedRouteID
                    dismiss()
                } label: {
                    Text(String(localized: "Use this brief for the next trip"))
                        .frame(maxWidth: .infinity)
                }
                .rydarProminentAction()
                .accessibilityIdentifier("useBrief")
            }
        }
    }

    @ViewBuilder
    private var routeSection: some View {
        Section {
            Button {
                importing = true
            } label: {
                Label(RouteHelpCopy.importButton, systemImage: "square.and.arrow.down")
            }
            .accessibilityIdentifier("importGPX")
            .accessibilityHint(RouteHelpCopy.importHint)
            DisclosureGroup(isExpanded: $showsRouteHelp) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(RouteHelpCopy.steps.enumerated()), id: \.offset) { index, step in
                        Text(verbatim: "\(index + 1). " + step)
                    }
                    Text(RouteHelpCopy.notNavigation)
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("routeHelpSteps")
            } label: {
                Text(RouteHelpCopy.question)
            }
            .accessibilityIdentifier("routeHelp")
            if let demo = RouteLibrary.demoRoute {
                Button {
                    open(demo)
                } label: {
                    Label(String(localized: "Demo route"), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                .accessibilityIdentifier("demoRoute")
            }
            if let importMessage {
                Text(importMessage)
                    .font(.subheadline)
                    .foregroundStyle(RydarTheme.warningText)
                    .accessibilityIdentifier("importError")
            }
        } header: {
            Text(String(localized: "Choose a route"))
        } footer: {
            Text(RouteHelpCopy.footer)
        }

        if !library.entries.isEmpty {
            Section(String(localized: "Saved routes")) {
                ForEach(library.entries) { entry in
                    Button {
                        if let saved = library.route(entry) {
                            open(saved, savedID: entry.id)
                        } else {
                            failImport(RouteImportError.unreadable)
                        }
                    } label: {
                        LabeledContent(entry.name, value: BriefCopy.distance(entry.lengthMeters))
                    }
                }
                .onDelete { offsets in
                    let selected = offsets.map { library.entries[$0] }
                    importMessage = nil
                    for entry in selected {
                        do {
                            try library.delete(entry)
                            clearDeletedRoute(entry.id)
                        } catch {
                            // This distinct failure means the GPX is gone even though its index row is not.
                            if error as? RouteLibraryError == .indexAfterDelete { clearDeletedRoute(entry.id) }
                            importMessage = BriefCopy.importError(error)
                            break
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func results(_ brief: CurveBrief) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(brief.routeName).font(.headline)
                Text(BriefCopy.summary(brief))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("briefSummary")
        }

        if brief.bends.isEmpty {
            Section {
                Text(String(localized: "RydAR found no bends it would warn for on this route. The road may be gentle, or RydAR's curve data may be missing or out of date here. Drive for what you see."))
                    .foregroundStyle(.secondary)
            }
        } else {
            Section(String(localized: "Review first")) {
                if brief.priority.isEmpty {
                    Text(String(localized: "No bends to review on this route."))
                        .foregroundStyle(.secondary)
                }
                ForEach(brief.priority) { row in
                    BendRow(row: row, brief: brief, showWhy: true)
                }
            }
            .accessibilityIdentifier("briefPriority")

            if !brief.paceChanges.isEmpty {
                Section(String(localized: "Where pace may change")) {
                    ForEach(brief.paceChanges) { row in
                        LabeledContent(BriefCopy.title(row), value: BriefCopy.paceChange(row))
                            .font(.subheadline)
                    }
                }
            }

            Section(String(localized: "All bends in route order")) {
                ForEach(brief.bends) { row in
                    BendRow(row: row, brief: brief, showWhy: false)
                }
            }
        }
    }

    private func open(_ route: RouteTrack, savedID: String? = nil) {
        importMessage = nil
        self.route = route
        savedRouteID = savedID
        compute(route)
    }

    private func clearDeletedRoute(_ id: String) {
        if savedRouteID == id {
            cancelComputation()
            route = nil
            savedRouteID = nil
            brief = nil
        }
        if trip.briefSourceRouteID == id { trip.brief = nil }
    }

    private func cancelComputation() {
        computation.invalidate()
        workTask?.cancel()
        workTask = nil
        working = false
    }

    private func failImport(_ error: Error) {
        cancelComputation()
        route = nil
        savedRouteID = nil
        brief = nil
        importMessage = BriefCopy.importError(error)
    }

    private func compute(_ route: RouteTrack) {
        workTask?.cancel()
        let token = computation.begin()
        working = true
        brief = nil
        let settings = BriefSettingsStore.settings(cruiseMPH: cruiseMPH)
        let store = self.store
        workTask = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return }
            let result = BendAhead.brief(route: route, store: store, settings: settings)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.computation.isCurrent(token) else { return }
                brief = result
                working = false
                workTask = nil
            }
        }
    }
}

struct BendRow: View {
    let row: BendForecast
    let brief: CurveBrief
    let showWhy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "#\(row.rank)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(row.priority ? RydarTheme.warningText : .secondary)
                Text(BriefCopy.title(row))
                    .font(.headline)
                Spacer()
                Text(BriefCopy.advice(row.adviceMPH))
                    .font(.headline.monospacedDigit())
            }
            Text(BriefCopy.shape(row))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(showWhy ? BriefCopy.why(row, in: brief) : BriefCopy.cue(row, in: brief))
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bend-\(row.id)")
    }
}

/// The release switch for the v3 Curve Brief and Trip Recap. Off hides the Curve Brief entry on Home; with no
/// brief there is no recap, so the app is the v2 app. A stored value under `defaultsKey` (launch argument,
/// test) overrides the default.
enum CurveBriefFlag {
    static let defaultsKey = "rydar.curveBrief"
    static let defaultEnabled = true

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? defaultEnabled
    }
}

/// The brief's inputs. Tread and the engine context come from the same stores the drive reads at trip start.
enum BriefSettingsStore {
    static let cruiseKey = "rydar.brief.cruiseMPH"

    /// Back to the default cruise speed. Called by Settings' confirmed resets.
    static func reset(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: cruiseKey)
    }

    static func settings(cruiseMPH: Double) -> BendAhead.Settings {
        var settings = BendAhead.Settings()
        settings.cruiseMPH = cruiseMPH
        settings.tread = TreadStore.choice ?? .unsure
        settings.context = EngineContext.current()
        return settings
    }
}

/// The Home screen card for a brief waiting for the next trip: the pre-departure briefing.
struct BriefReadyCard: View {
    @ObservedObject var trip: TripScreenBridge

    var body: some View {
        if let brief = trip.brief {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(String(localized: "Brief ready"), systemImage: "list.bullet.clipboard")
                        .font(.headline)
                    Spacer()
                    Button(String(localized: "Clear")) { trip.brief = nil }
                        .font(.subheadline)
                        .accessibilityIdentifier("clearBrief")
                }
                Text(brief.routeName)
                    .font(.subheadline.weight(.semibold))
                Text(BriefCopy.summary(brief))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !brief.priority.isEmpty {
                    Text(String(localized: "Review first"))
                        .font(.subheadline.weight(.semibold))
                    ForEach(brief.priority) { row in
                        Text(verbatim: "#\(row.rank) " + BriefCopy.title(row) + " · " + BriefCopy.paceChange(row))
                            .font(.subheadline)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .rydarGlassPlate()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("briefReady")
        }
    }
}
