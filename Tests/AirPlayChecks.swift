import AppKit
import Carbon

// Synthetic records use the four-character property keys in Music.sdef.
// No process lookup, Apple event delivery or real speaker is involved.
enum AirPlayChecks {
    private typealias AE = NSAppleEventDescriptor

    private static func key(_ tag: String) -> OSType {
        precondition(tag.utf8.count == 4)
        return tag.utf8.reduce(0) { ($0 << 8) | OSType($1) }
    }

    private static func output(_ id: Int32, selected: Bool = true, available: Bool = true,
                               audio: Bool = true, kind: String? = "kAPH", level: Int32? = 50) -> AE {
        let row = AE.record()
        row.setDescriptor(AE(int32: id), forKeyword: key("ID  "))
        row.setDescriptor(AE(string: "Speaker"), forKeyword: key("pnam"))
        row.setDescriptor(AE(boolean: selected), forKeyword: key("selc"))
        row.setDescriptor(AE(boolean: available), forKeyword: key("pAva"))
        row.setDescriptor(AE(boolean: audio), forKeyword: key("pAud"))
        if let kind { row.setDescriptor(AE(enumCode: key(kind)), forKeyword: key("pKnd")) }
        if let level { row.setDescriptor(AE(int32: level), forKeyword: key("pVol")) }
        return row
    }

    private static func list(_ rows: [AE]) -> AE {
        let result = AE.list()
        for row in rows { result.insert(row, at: result.numberOfItems + 1) }
        return result
    }

    static func run() throws {
        let none = try AirPlay.decode(list([]))
        let mac = try AirPlay.decode(list([output(1, kind: "kAPC")]))
        precondition(none.isEmpty && AirPlay.adjustableIDs(none).isEmpty)
        precondition(mac.count == 1 && !mac[0].canToggle(in: mac))
        precondition(mac[0].symbol == "laptopcomputer" && mac[0].canMatchVolume)
        print("OK: no AirPlay outputs and a single local output")
        let records = list([
            output(9, selected: false, audio: false), // Video-only, not selected.
            output(8, selected: false), output(7, available: false),
            output(6, level: -1), output(5, level: 101), output(4, level: nil),
            output(3, kind: "kXXX", level: 0), output(2, kind: nil, level: 100),
            output(1, kind: "kAPC")
        ])
        let rows = try AirPlay.decode(records)
        precondition(rows.map(\.id) == [1, 2, 3, 4, 5, 6, 7, 8])
        precondition(rows.map(\.name).allSatisfy { $0 == "Speaker" })
        precondition(rows[0].symbol == "laptopcomputer")
        precondition(rows[1].symbol == "hifispeaker" && rows[2].symbol == "hifispeaker")
        precondition(AirPlay.adjustableIDs(rows) == [1, 2, 3])
        precondition(rows[1].volume == 100 && rows[2].volume == 0)
        precondition(rows[3...5].allSatisfy { $0.volume == nil })
        precondition(!rows[6].available && !rows[7].selected && rows[7].volume == nil)
        let target = try AirPlay.matchTarget(master: 65, selected: rows)
        precondition(target == 65)

        // Real Music property lists on macOS 27 use 'magn' even for small IDs.
        func unsignedOutput(_ id: UInt32) -> AE {
            var number = id
            let row = output(0)
            let descriptor = AE(descriptorType: key("magn"), bytes: &number, length: 4)!
            row.setDescriptor(descriptor, forKeyword: key("ID  "))
            return row
        }
        let large = Int(UInt32.max)
        let mixed = try AirPlay.decode(list([unsignedOutput(17), output(18), unsignedOutput(.max)]))
        precondition(mixed.map(\.id) == [17, 18, large])
        precondition(AirPlay.adjustableIDs(mixed) == [17, 18, large])
        for id in [Int(Int32.min), -1, 0, 17, Int(Int32.max), large] {
            precondition(AirPlay.deviceID(AirPlay.deviceKey(id)!) == id)
        }
        precondition(AirPlay.deviceKey(large + 1) == nil)
        precondition(AirPlay.deviceKey(Int(Int32.min) - 1) == nil)

        let missingID = output(11)
        missingID.remove(withKeyword: key("ID  "))
        let textID = output(12)
        textID.setDescriptor(AE(string: "12"), forKeyword: key("ID  "))
        for invalid in [AE.record(), list([output(1), output(1)]), list([missingID]), list([textID]),
                        list([output(17), unsignedOutput(17)]), list([output(-1), unsignedOutput(.max)])] {
            do {
                _ = try AirPlay.decode(invalid)
                preconditionFailure("Ambiguous or malformed output list was accepted")
            } catch is AirPlay.Failure { }
        }
        print("OK: synthetic AirPlay records, duplicate names, hidden outputs, volume limits and ID validation")
    }
}
