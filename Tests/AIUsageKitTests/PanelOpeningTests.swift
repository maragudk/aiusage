import Testing

@testable import AIUsageKit

struct PanelOpeningTests {
    @Test
    func `a closed panel was not opened with option`() {
        #expect(!PanelOpening().withOption)
    }

    @Test(arguments: [false, true])
    func `the first key window of an opening decides`(optionHeld: Bool) {
        var opening = PanelOpening()
        opening.becameKey(optionHeld: optionHeld)
        #expect(opening.withOption == optionHeld)
    }

    @Test(arguments: [false, true])
    func `becoming key again while open changes nothing`(optionHeld: Bool) {
        var opening = PanelOpening()
        opening.becameKey(optionHeld: optionHeld)
        opening.becameKey(optionHeld: !optionHeld)
        #expect(opening.withOption == optionHeld)
    }

    @Test
    func `each opening decides afresh`() {
        var opening = PanelOpening()
        opening.becameKey(optionHeld: true)
        opening.closed()
        #expect(!opening.withOption)

        opening.becameKey(optionHeld: false)
        #expect(!opening.withOption)
        opening.closed()

        opening.becameKey(optionHeld: true)
        #expect(opening.withOption)
    }
}
