import Foundation

/// RSSI samples and test-step marks, written as the CSV that `firmware/shatter-node/tools/analyze_rssi.py`
/// reads next to the laptops' `rssi_log.py` files (columns `t,receiver,kind,rssi,label`, t in unix seconds).
struct RSSILog: Equatable, Sendable {
    enum Kind: String, Sendable {
        /// Every advert heard (this phone's own scan).
        case raw
        /// A listener's smoothed record (ESP32 anchors and stewards as the Medic hears them).
        case smoothed
        case start
        case end
    }

    struct Row: Equatable, Sendable {
        let time: Date
        let receiver: String
        let kind: Kind
        let rssi: Int?
        let label: String
    }

    let rows: [Row]
    let rawCounts: [String: Int]
    let lastRSSI: [String: Int]

    init() {
        self.init(rows: [], rawCounts: [:], lastRSSI: [:])
    }

    private init(rows: [Row], rawCounts: [String: Int], lastRSSI: [String: Int]) {
        self.rows = rows
        self.rawCounts = rawCounts
        self.lastRSSI = lastRSSI
    }

    func adding(receiver: String, kind: Kind, rssi: Int, at time: Date) -> RSSILog {
        var counts = rawCounts
        if kind == .raw { counts[receiver, default: 0] += 1 }
        var last = lastRSSI
        last[receiver] = rssi
        return RSSILog(
            rows: rows + [Row(time: time, receiver: receiver, kind: kind, rssi: rssi, label: "")],
            rawCounts: counts, lastRSSI: last
        )
    }

    func marking(_ kind: Kind, label: String, at time: Date, receiver: String) -> RSSILog {
        RSSILog(
            rows: rows + [Row(time: time, receiver: receiver, kind: kind, rssi: nil, label: label)],
            rawCounts: rawCounts, lastRSSI: lastRSSI
        )
    }

    func csv() -> String {
        let lines = rows.map { row in
            let seconds = String(format: "%.3f", row.time.timeIntervalSince1970)
            return "\(seconds),\(row.receiver),\(row.kind.rawValue),\(row.rssi.map(String.init) ?? ""),\(row.label)"
        }
        return (["t,receiver,kind,rssi,label"] + lines).joined(separator: "\n") + "\n"
    }
}
