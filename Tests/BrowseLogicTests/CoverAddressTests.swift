import Testing
@testable import BrowseLogic

@Suite("Cover addresses")
struct CoverAddressTests {
    private let still = "https://i.ytimg.com/vi/E_jWcIDqXq0/hqdefault.jpg?sqp=-oaymwEWCJADEOEBIAQqCggAEOADGC0guwJIWg&rs=AMzJL3"

    @Test("A video's still in a list: YouTube's own small one")
    func smallStill() {
        #expect(CoverAddress.candidates(still, width: 147, height: 147) == [still])
    }

    @Test("A large still: the best size first, the known one last")
    func largeStill() {
        let base = "https://i.ytimg.com/vi/E_jWcIDqXq0/"
        #expect(CoverAddress.candidates(still, width: 1620, height: 1620)
                == ["maxresdefault", "hq720", "sddefault", "hqdefault"].map { base + $0 + ".jpg" } + [still])
    }

    @Test("Which addresses are stills")
    func stillID() {
        #expect(CoverAddress.stillID(still) == "E_jWcIDqXq0")
        #expect(CoverAddress.stillID("https://i9.ytimg.com/vi_webp/coLerbRvgsQ/sddefault.webp") == "coLerbRvgsQ")
        #expect(CoverAddress.stillID("https://i.ytimg.com/pl_c/PLwR1545A9Prh_mbSLqAaE53R2hI_xzi3B/studio_square_thumbnail.jpg?sqp=C") == nil)
        #expect(CoverAddress.stillID("https://yt3.googleusercontent.com/abc=w120-h120-l90-rj") == nil)
    }

    @Test("Song covers and artist photos: the size goes into the address", arguments: [
        ("https://yt3.googleusercontent.com/a-b=w120-h120-l90-rj", "https://yt3.googleusercontent.com/a-b=w402-h300-l90-rj"),
        ("https://yt3.googleusercontent.com/ab=w120-h120-s-l90-rj", "https://yt3.googleusercontent.com/ab=w402-h300-s-l90-rj"),
        ("https://yt3.ggpht.com/ab=w60-c-h60-k-c0x00ffffff-no-l90-rj", "https://yt3.ggpht.com/ab=w402-c-h300-k-c0x00ffffff-no-l90-rj"),
        ("https://yt3.googleusercontent.com/ab=s576", "https://yt3.googleusercontent.com/ab=s402"),
        ("https://yt3.ggpht.com/ab=s48-c-k-c0x00000000-no-cc-rj-rp", "https://yt3.ggpht.com/ab=s402-c-k-c0x00000000-no-cc-rj-rp"),
    ])
    func sized(address: String, wanted: String) {
        #expect(CoverAddress.candidates(address, width: 402, height: 300) == [wanted, address])
    }

    @Test("Other addresses stay as they are", arguments: [
        "https://i.ytimg.com/pl_c/PL1/studio_square_thumbnail.jpg?sqp=s120-x&rs=s99",
        "file:///covers/1.jpg",
        "https://yt3.googleusercontent.com/without-a-size",
    ])
    func others(address: String) {
        #expect(CoverAddress.candidates(address, width: 600, height: 600) == [address])
    }
}
