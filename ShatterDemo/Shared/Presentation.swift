import Foundation

// View presentation models: everything a view shows is derived here so it can be unit-tested
// without UI-inspection libraries. Views stay thin.

enum SOSTone: Equatable, Sendable { case neutral, arming, countdown, alert }

/// Shared by the watch `SOSHoldView` and the phone `PhoneSOSButton`.
struct SOSPresentation: Equatable, Sendable {
    /// Watch caption under "Help is on the way": "At the Bar". Nil when the zone is unknown.
    static func zoneCaption(zoneName: String?) -> String? {
        guard let name = zoneName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return "At the \(name)"
    }

    let title: String
    let subtitle: String
    let ringProgress: Double
    let tone: SOSTone
    let showsCancel: Bool
    let showsImOK: Bool

    /// - idle: "Hold for SOS" / "Hold 3 seconds", ring 0, neutral
    /// - holding(p): "Keep holding…" / "Release to stop", ring p, arming
    /// - countdown(n): "Sending in n" / "Tap Cancel if this was a mistake", ring (5 - n) / 5, countdown, showsCancel
    /// - active: "SOS Active" / "Help is on the way", ring 1, alert, showsImOK
    init(state: SOSState) {
        switch state {
        case .idle:
            (title, subtitle, ringProgress, tone) = ("Hold for SOS", "Hold 3 seconds", 0, .neutral)
            (showsCancel, showsImOK) = (false, false)
        case .holding(let progress):
            (title, subtitle, ringProgress, tone) = ("Keep holding…", "Release to stop", progress, .arming)
            (showsCancel, showsImOK) = (false, false)
        case .countdown(let secondsLeft):
            let window = Double(SOSFlow.stopWindowSeconds)
            title = "Sending in \(secondsLeft)"
            subtitle = "Tap Cancel if this was a mistake"
            ringProgress = (window - Double(secondsLeft)) / window
            tone = .countdown
            (showsCancel, showsImOK) = (true, false)
        case .active:
            (title, subtitle, ringProgress, tone) = ("SOS Active", "Help is on the way", 1, .alert)
            (showsCancel, showsImOK) = (false, true)
        }
    }
}

/// Medic `UWBCompassView`.
struct CompassPresentation: Equatable, Sendable {
    let distanceText: String     // "6.4 m" (one decimal) or "—" when nil
    let arrowRadians: Double?    // atan2(x, -z) of the direction, nil without direction
    let hint: String?            // "Sweep phone slowly" without direction; "You're there" under 1 m; else nil

    static let closeEnoughMeters: Float = 1

    init(reading: UWBReading?) {
        distanceText = reading?.distance.map { String(format: "%.1f m", Double($0)) } ?? "—"
        arrowRadians = reading?.direction.map { atan2(Double($0.x), Double(-$0.z)) }
            ?? reading?.horizontalAngle.map { Double($0) }
        let hasHeading = reading?.hasHeading ?? false
        if let distance = reading?.distance, distance < Self.closeEnoughMeters, hasHeading {
            hint = "You're there"
        } else if !hasHeading {
            hint = "Sweep phone slowly"
        } else {
            hint = nil
        }
    }
}

/// Medic `MedicView` row.
struct IncidentPresentation: Equatable, Sendable {
    let title: String            // "SOS #<sosID in 4-digit uppercase hex, last 4 digits>", e.g. "SOS #00FF"
    let statusText: String       // "Red · Respond now" or "Cancelled by attendee"
    let isAlerting: Bool         // !isCancelled

    init(incident: Incident) {
        title = "SOS #" + String(format: "%04X", incident.sosID & 0xFFFF)
        statusText = incident.isCancelled ? "Cancelled by attendee" : "Red · Respond now"
        isAlerting = !incident.isCancelled
    }
}

/// `RootView` status pill.
struct StatusPill: Equatable, Sendable {
    let label: String
    let isOK: Bool

    /// Always three pills in order: "BLE On"/"BLE Off", "Watch ✓"/"No Watch", "UWB Ready"/"No UWB".
    static func pills(bluetoothOn: Bool, watchReachable: Bool, uwbSupported: Bool) -> [StatusPill] {
        [
            StatusPill(label: bluetoothOn ? "BLE On" : "BLE Off", isOK: bluetoothOn),
            StatusPill(label: watchReachable ? "Watch ✓" : "No Watch", isOK: watchReachable),
            StatusPill(label: uwbSupported ? "UWB Ready" : "No UWB", isOK: uwbSupported),
        ]
    }
}

/// Watch `AmbientVisualPage`.
struct AmbientPresentation: Equatable, Sendable {
    let colorHexes: [String]     // scene colors; ["#111111"] without a cue/scene
    let ringOnly: Bool           // true when luminance is reduced (wrist down / AOD)
    let opacity: Double          // 0.35 when luminance reduced, else 1
    let sceneName: String        // scene name or "Waiting for show"

    static let idleColor = "#111111"
    static let dimmedOpacity = 0.35

    init(cue: ShowCue?, isLuminanceReduced: Bool) {
        let scene = cue.flatMap { ShowPackData.scene($0.sceneID) }
        colorHexes = scene?.colorHexes ?? [Self.idleColor]
        sceneName = scene?.name ?? "Waiting for show"
        ringOnly = isLuminanceReduced
        opacity = isLuminanceReduced ? Self.dimmedOpacity : 1
    }
}

/// Watch `NowPlayingPage`.
struct NowPlayingPresentation: Equatable, Sendable {
    let title: String            // song title or "No song yet"
    let artist: String           // song artist or ""
    let buttonTitle: String      // "Save to Library" or "Saved"
    let canSave: Bool            // a song is playing and not yet saved

    init(cue: ShowCue?, savedSongIDs: Set<Int>) {
        let song = cue.flatMap { ShowPackData.song($0.songID) }
        let isSaved = song.map { savedSongIDs.contains($0.id) } ?? false
        title = song?.title ?? "No song yet"
        artist = song?.artist ?? ""
        buttonTitle = isSaved ? "Saved" : "Save to Library"
        canSave = song != nil && !isSaved
    }
}
