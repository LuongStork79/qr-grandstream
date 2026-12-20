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
