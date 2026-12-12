import Foundation

/// Holds the RSSI test log. Deliberately not an `ObservableObject`: samples arrive many times a second and
/// publishing each one re-rendered the whole screen (the hall freeze); the test view polls it once a second.
@MainActor
final class RSSIRecorder {
    private(set) var log = RSSILog()
    private(set) var isRecording = false

    func start() {
        isRecording = true
    }

    func stop() {
        isRecording = false
    }

    func clear() {
        log = RSSILog()
    }

    func add(receiver: String, kind: RSSILog.Kind, rssi: Int, at time: Date = Date()) {
        guard isRecording else { return }
        log = log.adding(receiver: receiver, kind: kind, rssi: rssi, at: time)
    }

    func mark(_ kind: RSSILog.Kind, label: String, receiver: String, at time: Date = Date()) {
        log = log.marking(kind, label: label, at: time, receiver: receiver)
    }

    /// Writes the CSV to a temporary file for the share sheet.
    func exportCSV(name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rssi-\(name).csv")
        try log.csv().write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
