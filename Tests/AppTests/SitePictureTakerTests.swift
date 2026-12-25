import Foundation
import GitCore
import Testing
@testable import Heres

private let start = ContinuousClock.now
private let version = try! CommitHash(String(repeating: "a", count: 40))

private func at(_ seconds: Double) -> ContinuousClock.Instant {
    start + .seconds(seconds)
}

private func held(_ address: String) -> PictureHold.Held {
    PictureHold.Held(version: version, takenAt: Date(timeIntervalSince1970: 1_700_000_000), picture: TakenPicture(address: address, images: [:], cut: []))
}

@Suite struct SitePictureTakerTests {
    @Suite struct Layout {
        @Test(arguments: [
            (500, [PictureTile(scroll: 0, top: 0, height: 800)]),
            (800, [PictureTile(scroll: 0, top: 0, height: 800)]),
            (1_000, [PictureTile(scroll: 0, top: 0, height: 800), PictureTile(scroll: 200, top: 800, height: 200)]),
            (1_600, [PictureTile(scroll: 0, top: 0, height: 800), PictureTile(scroll: 800, top: 800, height: 800)]),
        ])
        func tilesCoverThePageWindowByWindow(pageHeight: Int, tiles: [PictureTile]) {
            #expect(PictureLayout.tiles(pageHeight: pageHeight, windowHeight: 800) == tiles)
        }

        @Test(arguments: [16_000, 16_001, 40_000])
        func tilesEndAt16000Pixels(pageHeight: Int) {
            let tiles = PictureLayout.tiles(pageHeight: pageHeight, windowHeight: 800)

            #expect(tiles.count == 20)
            #expect(tiles.last == PictureTile(scroll: 15_200, top: 15_200, height: 800))
        }

        @Test func aPhonesLastTileAt16000PixelsIsCutToWhatRemains() {
            #expect(PictureLayout.tiles(pageHeight: 20_000, windowHeight: 844).last == PictureTile(scroll: 15_192, top: 15_192, height: 808))
        }

        @Test(arguments: [(16_000, false), (16_001, true)])
        func onlyALongerPageIsCut(pageHeight: Int, isCut: Bool) {
            #expect(PictureLayout.isCut(pageHeight: pageHeight) == isCut)
        }

        @Test func picturesAre1280And780PixelsWide() {
            #expect(SitePictures.widths.map { $0 * PictureLayout.scale(width: $0) } == [1_280, 780])
        }
    }

    @Suite struct Stillness {
        @Test func filesThatHaventChangedNeedNoWait() {
            #expect(StillFiles.wait(at: at(0), since: at(0), lastChange: nil) == nil)
            #expect(StillFiles.wait(at: at(0), since: at(0), lastChange: at(-2)) == nil)
        }

        @Test func aChangeIsWaitedOutForTwoSeconds() {
            #expect(StillFiles.wait(at: at(0), since: at(0), lastChange: at(-0.5)) == .seconds(1.5))
            #expect(StillFiles.wait(at: at(1.5), since: at(0), lastChange: at(1)) == .seconds(1.5))
            #expect(StillFiles.wait(at: at(3), since: at(0), lastChange: at(1)) == nil)
        }

        @Test func constantChangesAreWaitedOutForTenSecondsInAll() {
            #expect(StillFiles.wait(at: at(9), since: at(0), lastChange: at(9)) == .seconds(1))
            #expect(StillFiles.wait(at: at(10), since: at(0), lastChange: at(10)) == nil)
        }
    }

    @Suite struct Hold {
        @Test func aHeldPictureIsTakenOnce() {
            var hold = PictureHold()
            let id = hold.hold(held("/"))

            #expect(hold.take(id) == held("/"))
            #expect(hold.take(id) == nil)
        }

        @Test func theNextPictureReplacesTheOneHeld() {
            var hold = PictureHold()
            let first = hold.hold(held("/")), second = hold.hold(held("/about"))

            #expect(hold.take(first) == nil)
            #expect(hold.take(second) == held("/about"))
        }

        @Test func aDroppedPictureIsGone() {
            var hold = PictureHold()
            let id = hold.hold(held("/"))
            hold.drop()

            #expect(hold.take(id) == nil)
        }
    }

    @Suite @MainActor struct Turns {
        @Test func aSecondTakeWaitsForTheFirstToEnd() async {
            let turns = PictureTurns()
            #expect(await turns.wait())
            var ended = false
            let second = Task {
                let turn = await turns.wait()
                return turn && ended
            }
            await Task.yield()
            ended = true
            turns.end()

            #expect(await second.value)
        }

        @Test func aCancelledTakeLeavesItsPlaceToTheNext() async {
            let turns = PictureTurns()
            #expect(await turns.wait())
            let cancelled = Task { await turns.wait() }
            await Task.yield()
            let next = Task { await turns.wait() }
            await Task.yield()
            cancelled.cancel()

            #expect(await cancelled.value == false)
            turns.end()
            #expect(await next.value)
        }
    }
}
