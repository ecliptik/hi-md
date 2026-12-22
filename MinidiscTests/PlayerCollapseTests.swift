import CoreGraphics
import Testing
@testable import Minidisc

/// The full player closes along the finger's movement and at its speed.
@MainActor
struct PlayerCollapseTests {
    private func configuration(dragOffset: CGFloat) -> PlayerContainerConfiguration {
        let configuration = PlayerContainerConfiguration()
        configuration.minimisedPlayerRect = CGRect(x: 20, y: 700, width: 350, height: 48)
        configuration.dragOffset = dragOffset
        return configuration
    }

    @Test func speedIsRelativeToTheDistanceLeft() {
        #expect(configuration(dragOffset: 300).collapseVelocity(releaseVelocity: 800) == 2)
        #expect(configuration(dragOffset: 500).collapseVelocity(releaseVelocity: 800) == 4)
    }

    @Test func aButtonOrAnUpwardReleaseStartsFromRest() {
        #expect(configuration(dragOffset: 0).collapseVelocity(releaseVelocity: 0) == 0)
        #expect(configuration(dragOffset: 300).collapseVelocity(releaseVelocity: -500) == 0)
    }

    @Test func aHardFlickIsCapped() {
        #expect(configuration(dragOffset: 300).collapseVelocity(releaseVelocity: 20_000) == 12)
    }

    @Test func aPlayerDraggedPastTheMiniPlayerReturnsFromRest() {
        #expect(configuration(dragOffset: 760).collapseVelocity(releaseVelocity: 5_000) == 0)
    }

    /// The player must never move back up after being let go.
    @Test(arguments: [40, 200, 437, 600] as [CGFloat])
    func aSwipedPlayerOnlyMovesDown(releaseOffset: CGFloat) {
        let mini = CGRect(x: 20, y: 700, width: 350, height: 48)
        let path = PlayerCollapsePath(minimisedRect: mini, windowHeight: 874, releaseOffset: releaseOffset)
        func height(_ progress: CGFloat) -> CGFloat { 874 + (48 - 874) * progress }
        let steps = stride(from: 0, through: 1, by: 0.05).map { CGFloat($0) }
        let tops = steps.map { path.top(progress: $0, height: height($0), dragOffset: 0) }
        #expect(tops.first == releaseOffset)
        #expect(zip(tops, tops.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(abs(path.top(progress: 1, height: 48, dragOffset: 0) - mini.minY) < 0.001)
        #expect(abs(path.visibleHeight(progress: 1, height: 48) - 48) < 0.001)
        // Nothing is cut off on screen at the moment of release.
        #expect(releaseOffset + path.visibleHeight(progress: 0, height: 874) >= 874)
    }

    @Test func aButtonKeepsTheBottomEdgeOnTheMiniPlayer() {
        let mini = CGRect(x: 20, y: 700, width: 350, height: 48)
        let path = PlayerCollapsePath(minimisedRect: mini, windowHeight: 874, releaseOffset: nil)
        #expect(path.top(progress: 0, height: 874, dragOffset: 0) == 0)
        #expect(path.top(progress: 1, height: 48, dragOffset: 0) == mini.minY)
        #expect(path.visibleHeight(progress: 0.5, height: 461) == 461)
    }

    @Test func aFinishedCollapseKeepsAPlayerThatWasReopened() {
        let configuration = configuration(dragOffset: 0)
        configuration.present(artwork: nil)
        configuration.expand(reduceMotion: true)
        // The earlier collapse finishes after a tap has opened the player again.
        configuration.finishDismissal()
        #expect(configuration.expandPlayer)
        #expect(configuration.attachExpandedPlayer)
    }

    @Test func aClosedPlayerHandsBackToTheMiniPlayer() {
        let configuration = configuration(dragOffset: 0)
        configuration.present(artwork: nil)
        configuration.expand(reduceMotion: true)
        configuration.dragOffset = 500
        configuration.dismiss(reduceMotion: true, releaseVelocity: 800)
        configuration.finishDismissal()
        #expect(!configuration.attachExpandedPlayer)
        #expect(configuration.dragOffset == 0)
        #expect(configuration.releaseOffset == nil)
    }
}
