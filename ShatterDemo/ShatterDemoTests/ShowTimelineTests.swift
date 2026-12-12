import Foundation
import Testing
@testable import ShatterDemo

@Suite("ShowTimeline")
struct ShowTimelineTests {
    private func cue(_ id: Int, at: TimeInterval, drop: Bool = false) -> ShowCue {
        ShowCue(id: id, at: at, songID: 1, sceneID: "intro_blue", hapticDrop: drop, pollID: nil)
    }

    private var cues: [ShowCue] {
        [cue(1, at: 0), cue(2, at: 8.5, drop: true), cue(3, at: 16), cue(4, at: 24, drop: true)]
    }

    // MARK: cues(from:to:)

    @Test("window is half-open: includes start, excludes end")
    func halfOpenWindow() {
        let result = ShowTimeline.cues(cues, from: 8.5, to: 16)
        #expect(result.map(\.id) == [2])
    }

    @Test("window includes a cue exactly at start")
    func includesStart() {
        #expect(ShowTimeline.cues(cues, from: 0, to: 1).map(\.id) == [1])
    }

    @Test("window excludes a cue exactly at end")
    func excludesEnd() {
        #expect(ShowTimeline.cues(cues, from: 0, to: 8.5).map(\.id) == [1])
    }

    @Test("empty window returns nothing")
    func emptyWindow() {
        #expect(ShowTimeline.cues(cues, from: 8.5, to: 8.5).isEmpty)
        #expect(ShowTimeline.cues(cues, from: 20, to: 10).isEmpty)
    }

    @Test("empty cue list returns nothing")
    func emptyCueList() {
        #expect(ShowTimeline.cues([], from: 0, to: 100).isEmpty)
    }

    @Test("results are sorted by time even if the input is not")
    func sortedByTime() {
        let shuffled = [cue(3, at: 16), cue(1, at: 0), cue(2, at: 8.5)]
        #expect(ShowTimeline.cues(shuffled, from: 0, to: 100).map(\.id) == [1, 2, 3])
    }

    @Test("cues at the same time are ordered by id")
    func tieBreakById() {
        let tied = [cue(9, at: 5), cue(4, at: 5), cue(7, at: 5)]
        #expect(ShowTimeline.cues(tied, from: 0, to: 10).map(\.id) == [4, 7, 9])
    }

    @Test("each cue fires exactly once when sweeping 0 to 50s", arguments: [0.1, 0.37, 1.0, 2.9])
    func eachCueFiresOnce(step: Double) {
        let all = ShowPackData.cues
        var fired: [Int] = []
        var previous = 0.0
        while previous < 50 {
            let next = min(previous + step, 50.0001)
            fired += ShowTimeline.cues(all, from: previous, to: next).map(\.id)
            previous = next
        }
        #expect(fired == all.map(\.id))
    }

    // MARK: currentCue / nextCue / nextDrop

    @Test("currentCue is nil before the first cue")
    func currentCueBeforeFirst() {
        let late = [cue(1, at: 5), cue(2, at: 10)]
        #expect(ShowTimeline.currentCue(late, at: 4.9) == nil)
    }

    @Test("currentCue is the latest cue with at <= time")
    func currentCueLatest() {
        #expect(ShowTimeline.currentCue(cues, at: 0)?.id == 1)
        #expect(ShowTimeline.currentCue(cues, at: 8.4)?.id == 1)
        #expect(ShowTimeline.currentCue(cues, at: 8.5)?.id == 2)
        #expect(ShowTimeline.currentCue(cues, at: 1000)?.id == 4)
    }

    @Test("currentCue works on an unsorted list")
    func currentCueUnsorted() {
        let shuffled = [cue(3, at: 16), cue(1, at: 0), cue(2, at: 8.5)]
        #expect(ShowTimeline.currentCue(shuffled, at: 10)?.id == 2)
    }

    @Test("nextCue is the first cue strictly after the time")
    func nextCueStrictlyAfter() {
        #expect(ShowTimeline.nextCue(cues, after: -1)?.id == 1)
        #expect(ShowTimeline.nextCue(cues, after: 0)?.id == 2)
        #expect(ShowTimeline.nextCue(cues, after: 8.5)?.id == 3)
        #expect(ShowTimeline.nextCue(cues, after: 8.4)?.id == 2)
    }

    @Test("nextCue is nil after the last cue")
    func nextCueAfterLast() {
        #expect(ShowTimeline.nextCue(cues, after: 24) == nil)
        #expect(ShowTimeline.nextCue([], after: 0) == nil)
    }

    @Test("nextDrop skips cues without a haptic drop")
    func nextDropSkipsNonDrops() {
        #expect(ShowTimeline.nextDrop(cues, after: -1)?.id == 2)
        #expect(ShowTimeline.nextDrop(cues, after: 8.5)?.id == 4)
    }

    @Test("nextDrop is strictly after the time and nil when none remain")
    func nextDropBounds() {
        #expect(ShowTimeline.nextDrop(cues, after: 24) == nil)
        #expect(ShowTimeline.nextDrop([cue(1, at: 1)], after: 0) == nil)
    }
}

@Suite("ShowPackData")
struct ShowPackDataTests {
    @Test("cues are sorted by time")
    func cuesSorted() {
        let times = ShowPackData.cues.map(\.at)
        #expect(times == times.sorted())
    }

    @Test("cue IDs are unique")
    func cueIDsUnique() {
        let ids = ShowPackData.cues.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test("the first three cue times are 0.0, 8.5 and 16.0")
    func firstCueTimes() {
        #expect(ShowPackData.cues.prefix(3).map(\.at) == [0.0, 8.5, 16.0])
    }

    @Test("every cue songID resolves through song(_:)")
    func songsResolve() {
        for cue in ShowPackData.cues {
            #expect(ShowPackData.song(cue.songID) != nil, "cue \(cue.id) songID \(cue.songID)")
        }
    }

    @Test("every cue sceneID resolves through scene(_:)")
    func scenesResolve() {
        for cue in ShowPackData.cues {
            #expect(ShowPackData.scene(cue.sceneID) != nil, "cue \(cue.id) sceneID \(cue.sceneID)")
        }
    }

    @Test("every cue pollID resolves through poll(_:)")
    func pollsResolve() {
        for cue in ShowPackData.cues {
            guard let pollID = cue.pollID else { continue }
            #expect(ShowPackData.poll(pollID) != nil, "cue \(cue.id) pollID \(pollID)")
        }
    }

    @Test("lookups return the matching record")
    func lookupsReturnMatch() {
        #expect(ShowPackData.song(1)?.title == "Yellow")
        #expect(ShowPackData.scene("chorus_gold")?.name == "Chorus")
        #expect(ShowPackData.poll(1)?.options.count == 2)
    }

    @Test("lookups return nil for unknown IDs")
    func lookupsUnknown() {
        #expect(ShowPackData.song(999) == nil)
        #expect(ShowPackData.scene("nope") == nil)
        #expect(ShowPackData.poll(999) == nil)
    }

    @Test("every scene has at least one color")
    func scenesHaveColors() {
        #expect(ShowPackData.scenes.allSatisfy { !$0.colorHexes.isEmpty })
    }

    @Test("mockConcertCues are sorted, unique, and resolve all references")
    func mockConcertCuesValid() {
        let cues = ShowPackData.mockConcertCues
        #expect(!cues.isEmpty)
        #expect(cues.map(\.at) == cues.map(\.at).sorted())
        #expect(Set(cues.map(\.id)).count == cues.count)
        for cue in cues {
            #expect(ShowPackData.song(cue.songID) != nil)
            #expect(ShowPackData.scene(cue.sceneID) != nil)
            if let pollID = cue.pollID {
                #expect(ShowPackData.poll(pollID) != nil)
            }
        }
    }
}
