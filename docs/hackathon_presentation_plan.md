# Hackathon Presentation Plan — HTML Deck & Video-Synced Demo

> **Goal:** Deliver a zero-PowerPoint, offline-first **HTML/CSS/JS** presentation on the projector that embeds a local Coldplay concert video and automatically syncs the presenter's Apple Watch (and nearby demo devices) to the crowd lighting cues.

---

## 1. Why HTML Instead of PowerPoint
- **Native `<video>` `timeupdate` hooks:** Exact millisecond/second triggers from the Coldplay clip drive Watch color floods and haptic drops automatically.
- **100% Offline & Predictable:** Served from `localhost` with local `.mp4` assets—no internet buffering or slide-software codec glitches.
- **Optional Live Dashboard Slide:** Can display live SOS/triage state if connected to the local bridge.

---

## 2. Architecture: Video-to-Watch Sync

```text
[HTML Deck on Laptop] --(WebSocket over Hotspot)--> [Attendee iPhone] --(WatchConnectivity)--> [Apple Watch]
                                                          |
                                              (MultipeerConnectivity)
                                                          v
                                                [Medic / Bystander iPhones]
```

### Primary Path: Local WebSocket / HTTP Bridge
1. A lightweight local Python or Node server (~30 lines) serves `presentation/index.html` and runs a WebSocket server.
2. The `Attendee` iPhone connects to the laptop over **iPhone Personal Hotspot** (or Mac Wi-Fi sharing)—completely independent of venue Wi-Fi.
3. The Coldplay `<video>` element runs a cue table mapped to its exact visual drops:
   ```js
   const cues = [
     { at: 0.0,  sceneId: "intro_blue",  haptic: false },
     { at: 8.5,  sceneId: "chorus_gold", haptic: true  }, // matches crowd drop in video
     { at: 16.0, sceneId: "bridge_red",  haptic: false }
   ];
   ```
4. Crossing a timestamp sends a JSON `ShowCue` over WebSocket → `Attendee` iPhone → `WatchSyncService` → Apple Watch.

### Stage Backup: 1-Tap Timestamp-Matched Script
- The exact same `[0.0s, 8.5s, 16.0s]` timestamps live inside `ShowTimelineEngine` on the `Attendee` iPhone.
- If the local network hiccups, tap **"Start Show"** on the iPhone when pressing Play on the slide—human sync (~0.2s) still hits the drop cleanly.

---

## 3. Recommended Pitch Slide Flow
1. **Problem & Core Insight:** Concert emergencies in dense crowds + dead cell towers; phones stay in pockets, watches stay on wrists.
2. **Solution Overview:** Watch-first SOS + crowd ambient engagement.
3. **Live Vibe Demo (Coldplay Video Slide):** Video plays on projector → wrist starts down (minimal AOD) → wrist raises as the crowd lights up and Watch hits the haptic drop in sync.
4. **Live Safety Demo (SOS + UWB):** Hold **SOS** on the Watch during the show → `Medic` iPhone receives the alert and pinpoints the Watch/Attendee using the live **Find My–style UWB arrow + distance**.
5. **Production Roadmap:** Multi-hop BLE mesh, `CMAltimeter` 3D multi-tier stadiums, Crowd Shapes, and B2B2C festival distribution.
