import SwiftUI

/// "Report a wrong or missing curve". The report is saved on this iPhone. Nothing is sent from here.
struct ReportCurveSheet: View {
    var onDone: () -> Void
    @State private var kind: CurveReportKind = .wrongCurve
    @State private var curveText: String
    @State private var note = ""
    @State private var errorText: String?

    init(curveID: String?, onDone: @escaping () -> Void) {
        self.onDone = onDone
        _curveText = State(initialValue: curveID ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("What is wrong", selection: $kind) {
                        ForEach(CurveReportKind.allCases) { option in
                            Text(localizedText(option.label)).tag(option)
                        }
                    }
                    .accessibilityIdentifier("reportKind")
                }
                Section {
                    TextField("Curve ID (optional)", text: $curveText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("reportCurveID")
                    TextField("What did you see? (optional)", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("reportNote")
                } footer: {
                    Text("Saved on this iPhone only. Do not put your name or home address in the note. Nothing is sent unless you email or share your reports from Settings.")
                }
                if let errorText {
                    Text(verbatim: errorText)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("reportError")
                }
            }
            .navigationTitle("Report a curve")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDone)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("reportSave")
                }
            }
        }
    }

    private func save() {
        do {
            try CurveReportStore.shared.add(kind: kind, curveID: curveText, note: note, appVersion: PassUpload.appVersion)
            onDone()
        } catch CurveReportError.badCurveID {
            errorText = String(localized: "That is not a RydAR curve ID. Leave it empty if you do not have one.")
        } catch CurveReportError.empty {
            errorText = String(localized: "Add a curve ID or a short note.")
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// One line under a curve in the trip review.
struct ReportCurveButton: View {
    var curveID: String
    @State private var showReport = false

    var body: some View {
        Button("Report a problem with this curve") { showReport = true }
            .font(.footnote)
            .accessibilityIdentifier("reportCurve")
            .sheet(isPresented: $showReport) {
                ReportCurveSheet(curveID: curveID) { showReport = false }
            }
    }
}

struct RoadReportsScreen: View {
    @State private var reports: [CurveReport] = []
    @State private var errorText: String?
    @State private var showNew = false

    private var version: String { PassUpload.appVersion }

    var body: some View {
        List {
            Section {
                Button("Report a wrong or missing curve") { showNew = true }
                    .accessibilityIdentifier("newRoadReport")
            } footer: {
                Text(localizedText(RoadDataFreshness.roadsChangeNote))
            }

            Section {
                if let errorText {
                    Text(verbatim: errorText).foregroundStyle(.red)
                    if reports.isEmpty { deleteAllButton }
                } else if reports.isEmpty {
                    Text("Nothing saved.")
                        .foregroundStyle(.secondary)
                }
                ForEach(reports) { report in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(localizedText(report.kind.label)).font(.subheadline.weight(.semibold))
                        Text(verbatim: "\(report.curveID.map { String(localized: "Curve \($0)") } ?? String(localized: "No curve ID")) · \(report.createdOn)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if !report.note.isEmpty {
                            Text(report.note).font(.footnote)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { offsets in
                    do {
                        for index in offsets { try CurveReportStore.shared.remove(id: reports[index].id) }
                        reload()
                    } catch {
                        reload()
                        errorText = error.localizedDescription
                    }
                }
            } header: {
                Text("Saved on this iPhone").textCase(nil)
            } footer: {
                Text("RydAR never sends these by itself. Email or share them only if you want to.")
            }

            if !reports.isEmpty {
                Section {
                    Button("Email my reports to RydAR") {
                        if let link = CurveReportMail.mailtoURL(reports, appVersion: version) { UIApplication.shared.open(link) }
                    }
                    .accessibilityIdentifier("emailRoadReports")
                    ShareLink(item: CurveReportMail.body(reports, appVersion: version),
                              subject: Text(CurveReportMail.subject)) {
                        Text("Share my reports…")
                    }
                    .accessibilityIdentifier("shareRoadReports")
                    deleteAllButton
                } footer: {
                    Text("Email prepares a draft to \(CurveReportMail.recipient). Review it before sending: your email address and report details are visible to the recipient. If you have no mail app, use Share.")
                }
            }
        }
        .navigationTitle("Road reports")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .sheet(isPresented: $showNew, onDismiss: reload) {
            ReportCurveSheet(curveID: nil) { showNew = false }
        }
    }

    private var deleteAllButton: some View {
        Button("Delete all reports", role: .destructive) {
            do {
                try CurveReportStore.shared.removeAll().get()
                reload()
            } catch {
                errorText = error.localizedDescription
            }
        }
        .accessibilityIdentifier("deleteRoadReports")
    }

    private func reload() {
        do {
            reports = try CurveReportStore.shared.all()
            errorText = nil
        } catch {
            reports = []
            errorText = error.localizedDescription
        }
    }
}
