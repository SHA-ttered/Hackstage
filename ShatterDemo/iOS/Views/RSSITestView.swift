import SwiftUI
import UIKit

/// Receiver comparison: records this phone's RSSI, runs the step plan (Medic) and exports the CSV for
/// `tools/analyze_rssi.py`. Keeps the screen on while open so the phone keeps scanning in the foreground.
struct RSSITestView: View {
    let recorder: RSSIRecorder
    let receiverName: String
    let runsPlan: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var runner = RSSITestRunner()
    @State private var isRecording = false
    @State private var exportURL: URL?
    @State private var exportError: String?

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                List {
                    recordingSection
                    if runsPlan { planSection(now: context.date) }
                    liveSection
                    exportSection
                }
                .onChange(of: context.date) { _, now in finishIfDue(now) }
            }
            .navigationTitle("RSSI test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            isRecording = recorder.isRecording
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var recordingSection: some View {
        Section {
            Toggle("Record RSSI", isOn: Binding(get: { isRecording }, set: { on in
                if on { recorder.start() } else { recorder.stop() }
                isRecording = on
            }))
            Button("Clear log", role: .destructive) {
                recorder.clear()
                exportURL = nil
            }
        } footer: {
            Text("This phone logs as \(receiverName). Keep this screen open during the whole test.")
        }
    }

    @ViewBuilder
    private func planSection(now: Date) -> some View {
        Section("Step \(min(runner.index + 1, runner.plan.count)) of \(runner.plan.count)") {
            if let step = runner.current {
                Text(step.label).font(.headline.monospaced())
                Text(step.instruction)
                if let left = runner.remaining(at: now) {
                    Text("\(Int(left.rounded(.up))) s")
                        .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                        .frame(maxWidth: .infinity)
                    Text("Don't move anything until it buzzes.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button {
                        if !isRecording {
                            recorder.start()
                            isRecording = true
                        }
                        recorder.mark(.start, label: step.label, receiver: receiverName)
                        runner = runner.starting(at: Date())
                    } label: {
                        Text("Start (\(Int(step.seconds)) s)").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    HStack {
                        Button("Back") { runner = runner.goingBack() }.disabled(runner.index == 0)
                        Spacer()
                        Button("Skip") { runner = runner.advanced() }
                    }
                    .buttonStyle(.borderless)
                }
            } else {
                Text("All steps done. Export the log below.")
                Button("Run again from step 1") { runner = RSSITestRunner() }
            }
        }
    }

    private var liveSection: some View {
        Section("Heard (last value · raw packets)") {
            let log = recorder.log
            if log.lastRSSI.isEmpty {
                Text(isRecording ? "Nothing yet: is the attendee's SOS on?" : "Not recording").foregroundStyle(.secondary)
            }
            ForEach(log.lastRSSI.keys.sorted(), id: \.self) { name in
                HStack {
                    Text(name)
                    Spacer()
                    Text("\(log.lastRSSI[name] ?? 0) dBm").monospacedDigit()
                    Text(log.rawCounts[name].map { "· \($0)" } ?? "· smoothed")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    private var exportSection: some View {
        Section {
            Button("Prepare export (\(recorder.log.rows.count) rows)") {
                do {
                    exportURL = try recorder.exportCSV(name: "\(receiverName)-\(Self.stamp())")
                    exportError = nil
                } catch {
                    exportError = "Could not write the file: \(error.localizedDescription)"
                }
            }
            if let exportURL {
                ShareLink(item: exportURL) { Label("Send CSV (AirDrop to the laptop)", systemImage: "square.and.arrow.up") }
            }
            if let exportError { Text(exportError).foregroundStyle(.red) }
        }
    }

    /// Ends the running step when its time is up: end mark, buzz, next step waits for a tap.
    private func finishIfDue(_ now: Date) {
        guard let step = runner.finishedStep(at: now) else { return }
        recorder.mark(.end, label: step.label, receiver: receiverName, at: now)
        runner = runner.advanced()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HHmmss"
        return formatter.string(from: Date())
    }
}
