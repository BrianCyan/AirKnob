import AppKit
import Carbon

struct MusicOutput: Identifiable, Equatable {
    let id: Int
    let name: String
    let kind: String
    let selected: Bool
    let active: Bool
    let available: Bool
    let volume: Int?

    var canMatchVolume: Bool {
        guard selected, available, let volume else { return false }
        return (0...100).contains(volume)
    }

    var symbol: String {
        switch kind {
        case "kAPC": return "laptopcomputer"
        case "kAPH": return "homepod"
        case "kAPT": return "appletv"
        case "kAPV": return "tv"
        case "kAPB": return "headphones"
        default: return "hifispeaker"
        }
    }

    func canToggle(in outputs: [MusicOutput]) -> Bool {
        selected ? outputs.contains { $0.selected && $0.available && $0.id != id } : available
    }
}

// Only access the Music app's output list. A device name is never used as script source.
enum AirPlay {
    case list, select(Int, Bool), volume(Int, Int)

    var instruction: String {
        switch self {
        case .list: return ""
        case let .select(id, enabled):
            let check = enabled
                ? "if not (available of targetOutput) then error number -1728"
                : """
                  set others to (get every AirPlay device whose selected is true and available is true and id is not \(id))
                  if (count of others) is 0 then error number -2701
                  """
            return """
            set targetOutput to (get AirPlay device id \(id))
            \(check)
            set selected of targetOutput to \(enabled)
            """
        case let .volume(id, level):
            return """
            set targetOutput to (get AirPlay device id \(id))
            if not (selected of targetOutput and available of targetOutput) then error number -1728
            set sound volume of targetOutput to \(min(100, max(0, level)))
            """
        }
    }

    var script: String {
        """
        with timeout of 3 seconds
            tell application id "com.apple.Music"
                \(instruction)
                return (get properties of every AirPlay device)
            end tell
        end timeout
        """
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static let reader = NSAppleScript(source: AirPlay.list.script)

    func execute() throws -> [MusicOutput] {
        guard MusicCommand.runningMusic != nil else { throw Failure(message: tr("Open Music first.", "请先打开「音乐」")) }
        let action: NSAppleScript?
        if case .list = self { action = Self.reader }
        else { action = NSAppleScript(source: script) }
        var error: NSDictionary?
        let result = action?.executeAndReturnError(&error)
        guard let result, error == nil, result.descriptorType == typeAEList else {
            switch (error?[NSAppleScript.errorNumber] as? NSNumber)?.intValue {
            case -2701: throw Failure(message: tr("Select another available output first.", "请先选中另一台可用设备。"))
            case -1743: throw Failure(message: tr("Allow AirKnob to control Music in Privacy & Security → Automation.", "请在「自动化」中允许 AirKnob 控制「音乐」。"))
            case -1728: throw Failure(message: tr("The output changed. Refresh and try again.", "设备已变化，请刷新后重试。"))
            case -1712: throw Failure(message: tr("Music timed out. Refresh and try again.", "「音乐」响应超时，请刷新。"))
            default: throw Failure(message: tr("Check the output connection in the AirPlay menu in Music.", "无法更新输出，请在「音乐」的隔空播放菜单中检查连接。"))
            }
        }
        return try Self.decode(result)
    }

    private typealias AE = NSAppleEventDescriptor
    // Four-character property codes from Music.sdef.
    private static func code(_ value: String) -> OSType {
        value.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func object(_ type: OSType, form: Int, key: AE, in parent: AE) -> AE? {
        let record = AE.record()
        record.setDescriptor(AE(typeCode: type), forKeyword: OSType(keyAEDesiredClass))
        record.setDescriptor(AE(enumCode: OSType(form)), forKeyword: OSType(keyAEKeyForm))
        record.setDescriptor(key, forKeyword: OSType(keyAEKeyData))
        record.setDescriptor(parent, forKeyword: OSType(keyAEContainer))
        return record.coerce(toDescriptorType: OSType(typeObjectSpecifier))
    }

    // Address only the existing Music process. Never launch Music or prompt from a worker.
    private static func send(_ pid: pid_t, property: AE, value: Int32? = nil) throws -> AE {
        let request = AE(eventClass: kAECoreSuite, eventID: value == nil ? kAEGetData : kAESetData,
                         targetDescriptor: AE(processIdentifier: pid),
                         returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        request.setParam(property, forKeyword: keyDirectObject)
        if let value { request.setParam(AE(int32: value), forKeyword: keyAEData) }
        let reply = try request.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1.5)
        if let error = reply.paramDescriptor(forKeyword: keyErrorNumber), error.int32Value != 0 {
            throw Failure(message: tr("Music could not complete the change. Refresh and try again.", "「音乐」未能完成操作，请刷新后重试。"))
        }
        return reply
    }

    // Music returns unsigned 'magn' identifiers in its AirPlay property records.
    // Some versions return signed 'long'. Never coerce text or truncate a high bit.
    static func deviceID(_ value: NSAppleEventDescriptor) -> Int? {
        guard value.descriptorType == typeUInt32 || value.descriptorType == typeSInt32,
              value.data.count == MemoryLayout<UInt32>.size else { return nil }
        if value.descriptorType == typeSInt32 { return Int(value.int32Value) }
        return value.data.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
    }

    static func deviceKey(_ id: Int) -> NSAppleEventDescriptor? {
        if let signed = Int32(exactly: id) { return AE(int32: signed) }
        guard var unsigned = UInt32(exactly: id) else { return nil }
        return AE(descriptorType: typeUInt32, bytes: &unsigned, length: MemoryLayout<UInt32>.size)
    }

    private static func volumeProperty(deviceID: Int?) throws -> AE {
        let failure = Failure(message: tr("Music volume control is unavailable.", "无法识别「音乐」的音量控制。"))
        let parent: AE
        if let deviceID {
            guard let key = deviceKey(deviceID),
                  let device = object(code("cAPD"), form: formUniqueID, key: key, in: .null())
                else { throw failure }
            parent = device
        } else {
            parent = .null()
        }
        guard let property = object(OSType(typeProperty), form: formPropertyID,
                                    key: AE(typeCode: code("pVol")), in: parent) else { throw failure }
        return property
    }

    static func readLevel(pid: pid_t, deviceID: Int? = nil) throws -> Int {
        let reply = try send(pid, property: volumeProperty(deviceID: deviceID))
        guard let level = reply.paramDescriptor(forKeyword: keyDirectObject),
              level.descriptorType == typeSInt32, (0...100).contains(level.int32Value)
            else { throw Failure(message: tr("Could not read Music volume. Refresh and try again.", "无法读取「音乐」音量，请刷新后重试。")) }
        return Int(level.int32Value)
    }

    static func setDeviceLevel(pid: pid_t, id: Int, level: Int) throws {
        guard (0...100).contains(level) else { throw Failure(message: tr("Volume is out of range.", "音量超出范围。")) }
        _ = try send(pid, property: volumeProperty(deviceID: id), value: Int32(level))
    }

    // Music may report 32% for a group whose loudest device reports 31%.
    // Writing 32 to that device raises the master to 33. Freeze the *existing*
    // device ceiling and only bring lower devices up to that ceiling.
    static func matchTarget(master: Int, selected: [MusicOutput]) throws -> Int {
        guard (0...100).contains(master),
              let ceiling = selected.filter(\.canMatchVolume).compactMap(\.volume).max()
            else { throw Failure(message: tr("No selected output has an adjustable volume.", "没有可调节的输出设备。")) }
        return min(master, ceiling)
    }

    private static func selectedIDs(_ rows: [MusicOutput]) -> Set<Int> {
        Set(rows.filter(\.selected).map(\.id))
    }

    static func adjustableIDs(_ rows: [MusicOutput]) -> Set<Int> {
        Set(rows.filter(\.canMatchVolume).map(\.id))
    }

    static func matchVolumes(pid: pid_t, selected: [MusicOutput]) async throws -> (Int, [MusicOutput]) {
        let ids = selectedIDs(selected)
        let adjustable = adjustableIDs(selected)
        guard adjustable.count >= 2 else {
            throw Failure(message: tr("Select at least two outputs with adjustable volume.", "请先选择至少两台音量可调的输出设备。"))
        }
        let master = try readLevel(pid: pid)
        func currentGroup() throws -> [MusicOutput] {
            try Task.checkCancellation()
            let fresh = try snapshot(pid: pid)
            // A receiver can disappear or become adjustable without changing
            // its selected flag. Never add a new write target mid-operation.
            guard selectedIDs(fresh) == ids, adjustableIDs(fresh) == adjustable,
                  try readLevel(pid: pid) == master else {
                throw Failure(message: tr("Matching stopped because the master volume or outputs changed.", "主音量或输出设备已变化，同步已停止。"))
            }
            return fresh
        }
        let initial = try currentGroup()
        let target = try matchTarget(master: master, selected: initial)
        let members = initial.filter(\.canMatchVolume)
        if matched(members, with: initial, level: target) { return (target, initial) }
        try applyLevel(target, to: members, read: {
            let fresh = try currentGroup()
            guard try matchTarget(master: master, selected: fresh) == target else {
                throw Failure(message: tr("Matching stopped because a speaker volume changed.", "音箱音量已变化，同步已停止。"))
            }
            return fresh
        }, write: { try setDeviceLevel(pid: pid, id: $0, level: $1) })
        try await Task.sleep(for: .milliseconds(240))
        return (target, try currentGroup())
    }

    static func applyLevel(_ target: Int, to selected: [MusicOutput], read: () throws -> [MusicOutput],
                           write: (Int, Int) throws -> Void) throws {
        guard (0...100).contains(target) else { throw Failure(message: tr("Volume is out of range.", "音量超出范围。")) }
        for output in selected where output.canMatchVolume && output.volume != target {
            try Task.checkCancellation()
            let fresh = try read()
            guard let live = fresh.first(where: { $0.id == output.id }), live.canMatchVolume,
                  live.volume != target && live.volume == output.volume else { continue }
            try Task.checkCancellation()
            // A single speaker may reject a write. Continue and check actual levels afterwards.
            try? write(live.id, target)
        }
    }

    static func matched(_ selected: [MusicOutput], with fresh: [MusicOutput], level: Int) -> Bool {
        let expected = selected.filter(\.selected)
        return !expected.isEmpty && expected.allSatisfy { original in
            fresh.contains {
                guard $0.id == original.id, $0.canMatchVolume, let value = $0.volume else { return false }
                // Some receivers truncate to the next lower integer. Do not keep
                // sending a new gain for this one-step rounding difference.
                return value == level || (level > 1 && value == level - 1)
            }
        }
    }

    // One read-only event. No NSAppleScript objects or UI state cross threads.
    static func snapshot(pid: pid_t) throws -> [MusicOutput] {
        var ordinal = OSType(kAEAll)
        let failure = Failure(message: tr("Could not read the outputs. Try refreshing.", "暂时无法读取输出设备，请刷新。"))
        guard let all = AE(descriptorType: OSType(typeAbsoluteOrdinal), bytes: &ordinal, length: 4),
              let devices = object(code("cAPD"), form: formAbsolutePosition, key: all, in: .null()),
              let properties = object(OSType(typeProperty), form: formPropertyID,
                                      key: AE(typeCode: code("pALL")), in: devices) else { throw failure }
        let reply = try send(pid, property: properties)
        guard let rows = reply.paramDescriptor(forKeyword: keyDirectObject),
              rows.descriptorType == typeAEList else { throw failure }
        return try decode(rows)
    }

    static func decode(_ result: NSAppleEventDescriptor) throws -> [MusicOutput] {
        let failure = Failure(message: tr("Could not identify the outputs. Try refreshing.", "未能识别输出设备，请刷新。"))
        guard result.descriptorType == typeAEList else { throw failure }
        var outputs: [MusicOutput] = []
        var seen = Set<UInt32>()
        for index in 0..<result.numberOfItems {
            guard let row = result.atIndex(index + 1),
                  let selected = row.forKeyword(code("selc"))?.booleanValue else { throw failure }
            guard selected || row.forKeyword(code("pAud"))?.booleanValue == true else { continue }
            // Names need not be unique. Reject ambiguous or coerced device IDs
            // rather than risk directing a write to the wrong output.
            guard let identifier = row.forKeyword(code("ID  ")), let id = deviceID(identifier),
                  seen.insert(UInt32(truncatingIfNeeded: id)).inserted,
                  let name = row.forKeyword(code("pnam"))?.stringValue,
                  let available = row.forKeyword(code("pAva"))?.booleanValue
            else { throw failure }
            let kind = row.forKeyword(code("pKnd")).map { descriptor in
                withUnsafeBytes(of: descriptor.enumCodeValue.bigEndian) { String(decoding: $0, as: UTF8.self) }
            } ?? ""
            let level = row.forKeyword(code("pVol"))
            let volume = selected && level?.descriptorType == typeSInt32 ? level.map { Int($0.int32Value) } : nil
            outputs.append(MusicOutput(id: id, name: name, kind: kind, selected: selected,
                                       active: row.forKeyword(code("pAct"))?.booleanValue ?? false,
                                       available: available, volume: volume.flatMap { (0...100).contains($0) ? $0 : nil }))
        }
        return outputs.sorted {
            if $0.selected != $1.selected { return $0.selected }
            if $0.available != $1.available { return $0.available }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}

// The first turn starts a read immediately. During a burst keep at most one latest
// request waiting, then read once more after Music has propagated the final value.
@MainActor final class AirPlaySync {
    typealias Snapshot = Result<[MusicOutput], Error>
    typealias Delivery = (Snapshot) -> Void
    private let read: @Sendable (pid_t) throws -> [MusicOutput]
    private var pending: (pid_t, Delivery)?
    private var worker: Task<Void, Never>?
    private var settle: Task<Void, Never>?
    private var nextRead = ContinuousClock.now

    init(read: @escaping @Sendable (pid_t) throws -> [MusicOutput] = { try AirPlay.snapshot(pid: $0) }) {
        self.read = read
    }

    func request(_ pid: pid_t, volumeChanged: Bool, deliver: @escaping Delivery) {
        enqueue(pid, deliver)
        guard volumeChanged else { return }
        settle?.cancel()
        settle = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(240)) } catch { return }
            self?.enqueue(pid, deliver)
            self?.settle = nil
        }
    }

    private func enqueue(_ pid: pid_t, _ deliver: @escaping Delivery) {
        pending = (pid, deliver)
        guard worker == nil else { return }
        worker = Task {
            while pending != nil {
                if nextRead > .now {
                    do { try await Task.sleep(until: nextRead, clock: .continuous) } catch { return }
                }
                guard !Task.isCancelled, let (source, publish) = pending else { return }
                pending = nil
                nextRead = .now.advanced(by: .milliseconds(85))
                let result = await Task.detached(priority: .userInitiated) { [read] in
                    Result { try autoreleasepool { try read(source) } }
                }.value
                guard !Task.isCancelled else { return }
                publish(result)
            }
            worker = nil
        }
    }

    func cancel() {
        pending = nil
        settle?.cancel()
        settle = nil
        worker?.cancel()
        worker = nil
        nextRead = .now
    }
}
