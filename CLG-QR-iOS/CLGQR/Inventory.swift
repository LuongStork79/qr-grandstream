import Foundation

struct DeviceRecord: Identifiable, Codable {
    var id: String { projectName.lowercased() + "|" + mac }
    var projectName: String { project ?? "Chưa phân dự án" }
    let mac: String
    let serial: String
    let scannedAt: Date
    var project: String? = nil
    var protectedPWD: Data? = nil
    var syncedEndpoint: String? = nil
    var conflictEndpoint: String? = nil
}

enum ProjectName {
    static func parse(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard name.range(of: #"^[\p{L}\p{N}][\p{L}\p{M}\p{N} ._()/&-]{0,79}$"#, options: .regularExpression) != nil else { return nil }
        return name
    }
}

enum LabelCode {
    static func mac(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let body = text.replacingOccurrences(of: #"^MAC(?:\s+ADDRESS)?\s*[:=]\s*"#, with: "", options: .regularExpression)
        let match = #"^(?:[A-F0-9]{12}|(?:[A-F0-9]{2}:){5}[A-F0-9]{2}|(?:[A-F0-9]{2}-){5}[A-F0-9]{2})$"#
        guard body.range(of: match, options: .regularExpression) != nil else { return nil }
        let hex = body.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
        guard hex != "000000000000", hex != "FFFFFFFFFFFF" else { return nil }
        return stride(from: 0, to: 12, by: 2).map { offset in
            let index = hex.index(hex.startIndex, offsetBy: offset)
            return String(hex[index..<hex.index(index, offsetBy: 2)])
        }.joined(separator: ":")
    }

    static func serial(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let label = #"^(?:S/N|SN|SERIAL(?:\s+NUMBER)?)\s*[:=]\s*"#
        let explicitlyLabeled = text.range(of: label, options: .regularExpression) != nil
        let body = text.replacingOccurrences(of: label, with: "", options: .regularExpression)
        let grammar = explicitlyLabeled ? #"^[A-Z0-9][A-Z0-9-]{3,24}$"# : #"^(?:[0-9]{8,20}|[A-Z0-9]{10})$"#
        guard body.range(of: grammar, options: .regularExpression) != nil else { return nil }
        if !explicitlyLabeled, mac(body) != nil, body.range(of: #"[A-F]"#, options: .regularExpression) != nil {
            return nil
        }
        return body
    }
}

enum InventoryFile {
    static func csv(_ records: [DeviceRecord]) -> String {
        let iso = ISO8601DateFormatter()
        let rows = records.map { [cell($0.projectName), cell($0.mac), cell($0.serial), cell(iso.string(from: $0.scannedAt))].joined(separator: ",") }
        return (["Project,MAC,Serial,ScannedAtUTC"] + rows).joined(separator: "\r\n") + "\r\n"
    }

    private static func cell(_ value: String) -> String {
        let prefix = value.first.map { "=+-@\t\r\n".contains($0) } == true ? "'" : ""
        return "\"" + prefix + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

struct LabelObservation {
    let value: String
    let x: Double
    let y: Double
}

enum LabelFrame {
    static func readingOrder(_ input: [LabelObservation]) -> [String] {
        // Forward partial frames too so the rescan gate can tell whether the label has moved away.
        guard input.count == 3, Set(input.map(\.value)).count == 3 else { return input.map(\.value) }
        let byHeight = input.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
        var rows: [[LabelObservation]] = []
        for item in byHeight {
            if let first = rows.last?.first, item.y - first.y < 0.07 {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.flatMap { $0.sorted { $0.x < $1.x }.map(\.value) }
    }

    static func macSlot(_ codes: [String]) -> Int? {
        guard codes.count == 3, Set(codes).count == 3 else { return nil }
        let hits = codes.indices.filter { LabelCode.mac(codes[$0]) != nil }
        let labeled = hits.filter { hasPrefix(codes[$0], "MAC(?:\\s+ADDRESS)?") }
        if labeled.count == 1 { return labeled[0] }
        return hits.count == 1 ? hits[0] : nil
    }

    static func suggestedSerial(_ codes: [String], macSlot: Int) -> Int? {
        let rest = codes.indices.filter { $0 != macSlot }
        if let explicit = rest.first(where: { hasPrefix(codes[$0], "S/N|SN|SERIAL(?:\\s+NUMBER)?") }) {
            return explicit
        }
        if let pwd = rest.first(where: { hasPrefix(codes[$0], "PWD|PASSWORD") }) {
            return rest.first { $0 != pwd }
        }
        return rest.first { LabelCode.serial("SN:" + codes[$0]) != nil }
    }

    struct Triplet {
        let mac, serial, pwd: String
    }
    static func parse(_ raw: [String], using layout: LabelLayout) -> Triplet? {
        guard raw.count == 3, raw.indices.contains(layout.macIndex), raw.indices.contains(layout.serialIndex),
              layout.macIndex != layout.serialIndex, macSlot(raw) == layout.macIndex,
              let mac = LabelCode.mac(raw[layout.macIndex]),
              let pwdIndex = raw.indices.first(where: { $0 != layout.macIndex && $0 != layout.serialIndex }) else { return nil }
        let snRaw = raw[layout.serialIndex]
        let pwdRaw = raw[pwdIndex]
        guard !hasPrefix(snRaw, "PWD|PASSWORD"), !hasPrefix(pwdRaw, "S/N|SN|SERIAL(?:\\s+NUMBER)?") else { return nil }
        let serialValue = stripPrefix(snRaw, "S/N|SN|SERIAL(?:\\s+NUMBER)?")
        let pass = stripPrefix(pwdRaw, "PWD|PASSWORD")
        guard let sn = LabelCode.serial("SN:" + serialValue),
              !pass.isEmpty, pass.utf8.count <= 128, pass.rangeOfCharacter(from: .controlCharacters) == nil,
              LabelCode.mac(sn) != mac, LabelCode.mac(pass) != mac, sn != pass.uppercased() else { return nil }
        return Triplet(mac: mac, serial: sn, pwd: pass)
    }

    private static func hasPrefix(_ value: String, _ label: String) -> Bool {
        value.range(of: "^(?i:" + label + ")\\s*[:=]", options: .regularExpression) != nil
    }
    private static func stripPrefix(_ value: String, _ label: String) -> String {
        value.replacingOccurrences(of: "^(?i:" + label + ")\\s*[:=]\\s*", with: "", options: .regularExpression)
    }
}

struct LabelLayout: Codable {
    let macIndex: Int
    let serialIndex: Int
}

struct StableFrame {
    private var previous: [String] = []
    private var seenCount = 0
    private var lastHandled: [String] = []
    private var absenceCount = 0

    mutating func report(_ values: [String]) -> [String]? {
        // A single missed frame is common in autofocus; wait for several frames
        // without any code from the last label before treating it as a new pass.
        if !lastHandled.isEmpty {
            if Set(values).isDisjoint(with: lastHandled) {
                absenceCount += 1
                if absenceCount >= 3 { lastHandled = []; absenceCount = 0 }
            } else {
                absenceCount = 0
            }
        }
        guard values.count == 3, Set(values).count == 3 else {
            previous = []
            seenCount = 0
            return nil
        }
        if values == previous {
            seenCount = min(seenCount + 1, 2)
        } else {
            previous = values
            seenCount = 1
        }
        guard seenCount >= 2, values != lastHandled else { return nil }
        lastHandled = values
        absenceCount = 0
        return values
    }
}

enum InventoryState: String, CaseIterable, Identifiable {
    case synced, pending, conflict, offline
    var id: Self { self }
    var label: String {
        switch self {
        case .synced: return "Đã gửi"
        case .pending: return "Chờ gửi"
        case .conflict: return "Trùng trên Sheet"
        case .offline: return "Chỉ lưu máy"
        }
    }
}

extension DeviceRecord {
    func state(for endpoint: String) -> InventoryState {
        guard !endpoint.isEmpty, project != nil else { return .offline }
        if conflictEndpoint == endpoint { return .conflict }
        if syncedEndpoint == endpoint { return .synced }
        return .pending
    }
}

struct ProjectReport {
    struct Row {
        let mac: String
        let serial: String
        let scannedAt: Date
        let state: InventoryState
    }
    let project: String
    let createdAt: Date
    let rows: [Row]

    init(project: String, records: [DeviceRecord], endpoint: String, createdAt: Date = Date()) {
        self.project = project
        self.createdAt = createdAt
        let key = project.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased()
        rows = records.filter { $0.projectName.precomposedStringWithCanonicalMapping.lowercased() == key }
            .sorted {
                if $0.scannedAt != $1.scannedAt { return $0.scannedAt > $1.scannedAt }
                return $0.mac < $1.mac
            }
            .map { Row(mac: $0.mac, serial: $0.serial, scannedAt: $0.scannedAt, state: $0.state(for: endpoint)) }
    }

    func count(_ state: InventoryState) -> Int { rows.lazy.filter { $0.state == state }.count }

    var csv: String {
        let clock = ISO8601DateFormatter()
        let header = "STT,DuAn,MAC,Serial,GioQuetUTC,TrangThai"
        let lines = rows.enumerated().map { i, row in
            ([String(i + 1), project, row.mac, row.serial, clock.string(from: row.scannedAt), row.state.label])
                .map(Self.safeCSV).joined(separator: ",")
        }
        return ([header] + lines).joined(separator: "\r\n") + "\r\n"
    }

    private static func safeCSV(_ raw: String) -> String {
        let risky = raw.first.map { "=+-@\t\r\n".contains($0) } ?? false
        return "\"" + (risky ? "'" : "") + raw.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
