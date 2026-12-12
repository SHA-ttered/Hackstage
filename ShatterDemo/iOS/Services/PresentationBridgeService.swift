import Foundation
import Combine
import os

/// Optional WebSocket client for the laptop's HTML Coldplay deck (over Personal Hotspot).
/// `ShowTimelineEngine` takes over whenever this is disconnected.
@MainActor
final class PresentationBridgeService: ObservableObject {
    static let defaultURL = "ws://172.20.10.2:8765"
    static let sceneMatchWindow: TimeInterval = 0.5

    @Published private(set) var isConnected = false
    @Published private(set) var lastError: String?

    var onCue: ((ShowCue) -> Void)?

    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private let logger = Logger(subsystem: "com.shatter.demo", category: "PresentationBridge")

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Connects to a validated `ws://` / `wss://` URL; sets `lastError` ("Invalid server URL") otherwise.
    func connect(to urlString: String) {
        disconnect()
        guard let url = Self.validatedURL(urlString) else {
            lastError = "Invalid server URL"
            return
        }
        lastError = nil
        let task = session.webSocketTask(with: url)
        self.task = task
        task.resume()
        isConnected = true
        receiveNext(on: task)
    }

    func disconnect() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        isConnected = false
    }

    /// Only `ws`/`wss` URLs with a host.
    static func validatedURL(_ string: String) -> URL? {
        guard let components = URLComponents(string: string),
              let scheme = components.scheme?.lowercased(), ["ws", "wss"].contains(scheme),
              let host = components.host, !host.isEmpty else { return nil }
        return components.url
    }

    /// Parses one deck frame, e.g. `{"at": 8.5, "sceneId": "chorus_gold", "haptic": true}`, into the matching
    /// Show Pack cue: same `sceneID` with `|at - cue.at| < 0.5`, else the first cue with that scene.
    /// Unknown scenes or malformed JSON → nil.
    static func parse(_ text: String, cues: [ShowCue] = ShowPackData.cues) -> ShowCue? {
        guard let frame = try? JSONDecoder().decode(DeckFrame.self, from: Data(text.utf8)) else { return nil }
        let sameScene = cues.filter { $0.sceneID == frame.sceneId }
        let nearest = sameScene
            .filter { abs($0.at - frame.at) < sceneMatchWindow }
            .min { abs($0.at - frame.at) < abs($1.at - frame.at) }
        return nearest ?? sameScene.first
    }

    // MARK: - Private

    private struct DeckFrame: Decodable {
        let at: TimeInterval
        let sceneId: String
    }

    private func receiveNext(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in self?.handle(result, from: task) }
        }
    }

    private func handle(_ result: Result<URLSessionWebSocketTask.Message, Error>, from task: URLSessionWebSocketTask) {
        guard task === self.task else { return }
        switch result {
        case .failure(let error):
            logger.error("Deck connection failed: \(error.localizedDescription, privacy: .public)")
            lastError = "Deck disconnected"
            self.task = nil
            isConnected = false
        case .success(let message):
            if case .string(let text) = message, let cue = Self.parse(text) {
                onCue?(cue)
            }
            receiveNext(on: task)
        }
    }
}
