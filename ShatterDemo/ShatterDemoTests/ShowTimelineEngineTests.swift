import Foundation
import Testing
@testable import ShatterDemo

@MainActor
@Suite("ShowTimelineEngine")
struct ShowTimelineEngineTests {
    @MainActor private struct Rig {
        let clock = FakeClock(Date(timeIntervalSince1970: 1_000_000))
        let engine: ShowTimelineEngine
        let fired: FiredBox

        init() {
            let clock = clock
            engine = ShowTimelineEngine(cues: ShowPackData.cues, autoTick: false, now: { clock.now })
            let box = FiredBox()
            fired = box
            engine.onCue = { box.ids.append($0.id) }
        }

        func advance(_ seconds: TimeInterval) {
            clock.now = clock.now.addingTimeInterval(seconds)
            engine.tick()
        }
    }

    @MainActor
    final class FiredBox { var ids: [Int] = [] }

    @Test("a new engine is stopped at zero with no cue")
    func initialState() {
        let rig = Rig()
        #expect(rig.engine.isPlaying == false)
        #expect(rig.engine.elapsed == 0)
        #expect(rig.engine.currentCue == nil)
    }

    @Test("start fires the 0.0 cue exactly once")
    func startFiresFirstCue() {
        let rig = Rig()
        rig.engine.start()
        rig.engine.tick()
        rig.engine.tick()
        #expect(rig.engine.isPlaying)
        #expect(rig.fired.ids == [1])
        #expect(rig.engine.currentCue?.id == 1)
    }

    @Test("ticks fire each cue once and update currentCue and elapsed")
    func ticksFireCues() {
        let rig = Rig()
        rig.engine.start()
        rig.engine.tick()

        rig.advance(4)
        #expect(rig.fired.ids == [1])
        #expect(abs(rig.engine.elapsed - 4) < 0.001)

        rig.advance(5)   // 9s
        #expect(rig.fired.ids == [1, 2])
        #expect(rig.engine.currentCue?.id == 2)

        rig.advance(0.5)
        #expect(rig.fired.ids == [1, 2])

        rig.advance(7)   // 16.5s
        #expect(rig.fired.ids == [1, 2, 3])
        #expect(rig.engine.currentCue?.id == 3)
    }

    @Test("a long tick fires every skipped cue in order")
    func longTickFiresAll() {
        let rig = Rig()
        rig.engine.start()
        rig.advance(30)
        #expect(rig.fired.ids == [1, 2, 3, 4])
        #expect(rig.engine.currentCue?.id == 4)
    }

    @Test("pause freezes elapsed and ticks do nothing")
    func pauseFreezes() {
        let rig = Rig()
        rig.engine.start()
        rig.advance(5)
        let frozen = rig.engine.elapsed

        rig.engine.pause()
        rig.advance(20)

        #expect(rig.engine.isPlaying == false)
        #expect(rig.engine.elapsed == frozen)
        #expect(rig.fired.ids == [1])
    }

    @Test("resume continues from where it paused without duplicates")
    func resumeContinues() {
        let rig = Rig()
        rig.engine.start()
        rig.advance(5)
        rig.engine.pause()
        rig.advance(100)   // paused: nothing

        rig.engine.start()
        rig.advance(5)     // 10s of show time

        #expect(rig.engine.isPlaying)
        #expect(abs(rig.engine.elapsed - 10) < 0.001)
        #expect(rig.fired.ids == [1, 2])
    }

    @Test("nextCue jumps to and fires the next cue")
    func nextCue() {
        let rig = Rig()
        rig.engine.nextCue()
        #expect(rig.fired.ids == [2])
        #expect(rig.engine.currentCue?.id == 2)
        #expect(rig.engine.elapsed == 8.5)

        rig.engine.nextCue()
        #expect(rig.fired.ids == [2, 3])
        #expect(rig.engine.elapsed == 16)
    }

    @Test("a cue fired by nextCue is not fired again by the following tick")
    func nextCueNoDuplicateWhilePlaying() {
        let rig = Rig()
        rig.engine.start()
        rig.advance(1)
        rig.engine.nextCue()
        rig.advance(1)
        #expect(rig.fired.ids.filter { $0 == 2 }.count == 1)
    }

    @Test("triggerDrop jumps to the next haptic drop cue")
    func triggerDrop() {
        let rig = Rig()
        rig.engine.triggerDrop()
        #expect(rig.fired.ids == [2])
        #expect(rig.engine.elapsed == 8.5)

        rig.engine.triggerDrop()
        #expect(rig.fired.ids == [2, 5])
        #expect(rig.engine.currentCue?.hapticDrop == true)
        #expect(rig.engine.elapsed == 32)
    }

    @Test("reset stops and rewinds with no current cue")
    func reset() {
        let rig = Rig()
        rig.engine.start()
        rig.advance(10)

        rig.engine.reset()

        #expect(rig.engine.isPlaying == false)
        #expect(rig.engine.elapsed == 0)
        #expect(rig.engine.currentCue == nil)
    }

    @Test("after reset the show can play again from the first cue")
    func restartAfterReset() {
        let rig = Rig()
        rig.engine.start()
        rig.advance(10)
        rig.engine.reset()

        rig.engine.start()
        rig.engine.tick()

        #expect(rig.fired.ids == [1, 2, 1])
    }

    @Test("looping engine wraps back to the first cue after the last cue + padding")
    func loopsBackToFirstCue() {
        let clock = FakeClock(Date(timeIntervalSince1970: 1_000_000))
        let cues = [
            ShowCue(id: 1, at: 0.0, songID: 1, sceneID: "intro_blue", hapticDrop: false, pollID: nil),
            ShowCue(id: 2, at: 5.0, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil),
        ]
        let engine = ShowTimelineEngine(cues: cues, loops: true, loopPadding: 5.0, autoTick: false, now: { clock.now })
        var fired: [Int] = []
        engine.onCue = { fired.append($0.id) }

        engine.start()
        engine.tick()
        #expect(fired == [1])

        clock.now = clock.now.addingTimeInterval(6.0)
        engine.tick()
        #expect(fired == [1, 2])

        clock.now = clock.now.addingTimeInterval(4.5) // total 10.5s -> wraps past 10.0s duration to 0.5s
        engine.tick()
        #expect(fired == [1, 2, 1])
        #expect(engine.currentCue?.id == 1)
    }

    @Test("looping nextCue wraps from the last cue back to the first")
    func loopingNextCueWraps() {
        let cues = [
            ShowCue(id: 1, at: 0.0, songID: 1, sceneID: "intro_blue", hapticDrop: false, pollID: nil),
            ShowCue(id: 2, at: 5.0, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil),
        ]
        let engine = ShowTimelineEngine(cues: cues, loops: true, autoTick: false)
        engine.nextCue() // id 2
        engine.nextCue() // wraps to id 1
        #expect(engine.currentCue?.id == 1)
    }
}
