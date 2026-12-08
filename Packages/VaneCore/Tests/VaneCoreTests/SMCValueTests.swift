import Testing

@testable import VaneCore

struct SMCValueTests {
    @Test func decodesLittleEndianFloat() {
        // 2480.0 as IEEE 754, little-endian, the way Apple Silicon stores F0Ac.
        let value = SMCValue(key: "F0Ac", type: "flt ", bytes: [0x00, 0x00, 0x1B, 0x45])
        #expect(value.number == 2480)
    }

    @Test func decodesBigEndianIntegers() {
        #expect(SMCValue(key: "FNum", type: "ui8 ", bytes: [2]).number == 2)
        #expect(SMCValue(key: "#KEY", type: "ui32", bytes: [0, 0, 0x0A, 0x2B]).number == 2603)
        #expect(SMCValue(key: "test", type: "ui16", bytes: [0x01, 0x00]).number == 256)
    }

    @Test func decodesFixedPoint() {
        #expect(SMCValue(key: "TB0T", type: "sp78", bytes: [0x21, 0x80]).number == 33.5)
        #expect(SMCValue(key: "TB0T", type: "sp78", bytes: [0xFF, 0x00]).number == -1)
        #expect(SMCValue(key: "F0Ac", type: "fpe2", bytes: [0x26, 0xC0]).number == 2480)
    }

    @Test func rejectsWrongSizeAndUnknownTypes() {
        #expect(SMCValue(key: "F0Ac", type: "flt ", bytes: [0, 0]).number == nil)
        #expect(SMCValue(key: "test", type: "ch8*", bytes: [0x41]).number == nil)
    }

    @Test func encodesWhatItDecodes() throws {
        let float = try #require(SMCValue.encode(2480, type: "flt "))
        #expect(float == [0x00, 0x00, 0x1B, 0x45])
        #expect(SMCValue(key: "F0Tg", type: "flt ", bytes: float).number == 2480)
        #expect(SMCValue.encode(1, type: "ui8 ") == [1])
    }

    @Test func refusesUnwritableValues() {
        #expect(SMCValue.encode(256, type: "ui8 ") == nil)
        #expect(SMCValue.encode(-1, type: "ui8 ") == nil)
        #expect(SMCValue.encode(1, type: "sp78") == nil)
    }

    @Test func fourCCRoundTrips() {
        #expect(FourCC.code("FNum") == 0x464E_756D)
        #expect(FourCC.string(0x464E_756D) == "FNum")
    }

    @Test func nonASCIIKeysAreNotPrintable() {
        #expect(FourCC.isPrintable(0x464E_756D))
        #expect(!FourCC.isPrintable(0x464E_75FF))
        #expect(!FourCC.isPrintable(0x0000_0001))
    }
}
