import Foundation
import Testing
@testable import QueueLogic

@Suite("Sheet drag")
struct SheetDragTests {
    let height = 525.4

    @Test func followsTheFingerDown() {
        #expect(SheetDrag.offset(forTranslation: 0) == 0)
        #expect(SheetDrag.offset(forTranslation: 37.5) == 37.5)
        #expect(SheetDrag.offset(forTranslation: 600) == 600)
    }

    @Test func rubberBandsUpwardsAndNeverPassesTheLimit() {
        let small = SheetDrag.offset(forTranslation: -5)
        #expect(small < 0 && small > -5)
        for t in [-20.0, -100, -500, -5000] {
            let o = SheetDrag.offset(forTranslation: t)
            #expect(o < 0)
            #expect(o > -SheetDrag.rubberBandLimit)
        }
        #expect(SheetDrag.offset(forTranslation: -100) < SheetDrag.offset(forTranslation: -20))
    }

    @Test func progressIsClamped() {
        #expect(SheetDrag.progress(offset: -4, height: height) == 0)
        #expect(SheetDrag.progress(offset: height / 2, height: height) == 0.5)
        #expect(SheetDrag.progress(offset: height * 3, height: height) == 1)
        #expect(SheetDrag.progress(offset: 10, height: 0) == 0)
    }

    @Test func scrimFollowsTheDrag() {
        #expect(SheetDrag.scrimAlpha(configured: 0.65, offset: 0, height: height) == 0.65)
        #expect(SheetDrag.scrimAlpha(configured: 0.65, offset: -3, height: height) == 0.65)
        #expect(abs(SheetDrag.scrimAlpha(configured: 0.65, offset: height / 2, height: height) - 0.325) < 1e-9)
        #expect(SheetDrag.scrimAlpha(configured: 0.65, offset: height * 2, height: height) == 0)
    }

    @Test func closesPastAQuarterOfTheHeight() {
        let quarter = height * 0.25
        #expect(SheetDrag.decision(offset: quarter - 1, velocity: 0, height: height) == .springBack)
        #expect(SheetDrag.decision(offset: quarter + 1, velocity: 0, height: height) == .close)
        // Past the quarter it closes even if the finger was moving up a little.
        #expect(SheetDrag.decision(offset: quarter + 1, velocity: -200, height: height) == .close)
    }

    @Test func aFastFlickDownCloses() {
        #expect(SheetDrag.decision(offset: 10, velocity: 800, height: height) == .springBack)
        #expect(SheetDrag.decision(offset: 10, velocity: 801, height: height) == .close)
        #expect(SheetDrag.decision(offset: 10, velocity: -2000, height: height) == .springBack)
    }

    @Test func relativeVelocity() {
        #expect(SheetDrag.relativeVelocity(1000, from: 100, to: 600) == 2)
        #expect(SheetDrag.relativeVelocity(-300, from: 60, to: 0) == 5)
        #expect(SheetDrag.relativeVelocity(500, from: 0, to: 0.2) == 0)
    }

    @Test func listHandsOverOnlyAtItsTopAndMovingDown() {
        // At the top (offset == -inset), pulling down: the panel moves.
        #expect(SheetDrag.listAllowsDrag(contentOffsetY: -4.25, topInset: 4.25, listMoving: false,
                                         velocityX: 10, velocityY: 300))
        // Scrolled down: the list scrolls.
        #expect(!SheetDrag.listAllowsDrag(contentOffsetY: 120, topInset: 4.25, listMoving: false,
                                          velocityX: 0, velocityY: 300))
        // At the top but pushing up: the list scrolls.
        #expect(!SheetDrag.listAllowsDrag(contentOffsetY: -4.25, topInset: 4.25, listMoving: false,
                                          velocityX: 0, velocityY: -300))
        // Still decelerating or bouncing: the panel stays.
        #expect(!SheetDrag.listAllowsDrag(contentOffsetY: -30, topInset: 4.25, listMoving: true,
                                          velocityX: 0, velocityY: 300))
        // Mainly sideways: no.
        #expect(!SheetDrag.listAllowsDrag(contentOffsetY: -4.25, topInset: 4.25, listMoving: false,
                                          velocityX: 400, velocityY: 100))
    }

    @Test func headerTakesAnyVerticalPull() {
        #expect(SheetDrag.headerAllowsDrag(velocityX: 10, velocityY: 200))
        #expect(SheetDrag.headerAllowsDrag(velocityX: 10, velocityY: -200))
        #expect(!SheetDrag.headerAllowsDrag(velocityX: 300, velocityY: 20))
    }
}
