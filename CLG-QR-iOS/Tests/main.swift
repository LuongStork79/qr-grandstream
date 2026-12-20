import Foundation

assert(LabelCode.mac("MAC: aa-bb-cc-01-02-03") == "AA:BB:CC:01:02:03")
assert(LabelCode.mac("001122334455") == "00:11:22:33:44:55")
assert(LabelCode.mac("00:11-22:33-44:55") == nil)
assert(LabelCode.mac("FFFFFFFFFFFF") == nil)
assert(LabelCode.mac("PWD: ABC123") == nil)
assert(LabelCode.serial("SN: CLG-2026-01") == "CLG-2026-01")
assert(LabelCode.serial("123456789012") == "123456789012")
assert(LabelCode.serial("SN: CLG0000001\nPWD: XXXXXX") == nil)
assert(LabelCode.serial("PWD: A012345678") == nil)
assert(InventoryFile.csv([]) == "Project,MAC,Serial,ScannedAtUTC\r\n")
let fixture = DeviceRecord(mac: "AA:BB:CC:01:02:03", serial: "CLG-2026-01", scannedAt: Date(timeIntervalSince1970: 0))
assert(InventoryFile.csv([fixture]).contains("1970-01-01T00:00:00Z"))
assert(try! JSONDecoder().decode(DeviceRecord.self, from: JSONEncoder().encode(fixture)).serial == fixture.serial)
assert(ProjectName.parse("  Khách sạn A (Đợt 1)  ") == "Khách sạn A (Đợt 1)")
assert(ProjectName.parse("=IMPORTXML") == nil)
assert(ProjectName.parse("A\nB") == nil)
assert(fixture.projectName == "Chưa phân dự án")
let old = Data(#"{"mac":"AA:BB:CC:01:02:03","serial":"CLG-2026-01","scannedAt":0}"#.utf8)
assert((try! JSONDecoder().decode(DeviceRecord.self, from: old)).protectedPWD == nil)
print("Inventory tests passed")
let label = ["00:11:22:33:44:55", "0012345678", "PWD: a-Z0012"]
let layout = LabelLayout(macIndex: 0, serialIndex: 1)
assert(LabelFrame.parse(label, using: layout)?.pwd == "a-Z0012")
assert(LabelFrame.parse(label, using: LabelLayout(macIndex: 0, serialIndex: 2)) == nil)
assert(LabelFrame.parse(["0012345678", label[0], label[2]], using: layout) == nil)
assert(LabelFrame.macSlot([label[0], "00112233AABB", label[1]]) == nil)
assert(LabelFrame.readingOrder([
    LabelObservation(value: "C", x: 0.4, y: 0.64),
    LabelObservation(value: "B", x: 0.8, y: 0.18),
    LabelObservation(value: "A", x: 0.2, y: 0.20)
]) == ["A", "B", "C"])
var gate = StableFrame()
assert(gate.report(label) == nil)
assert(gate.report(label) == label)
assert(gate.report(label) == nil)
assert(gate.report([]) == nil)
let nextLabel = ["00:11:22:33:44:56", "0000234567", "00abc"]
assert(gate.report(nextLabel) == nil)
assert(gate.report(nextLabel) == nextLabel)
print("Continuous label parsing and repeat suppression passed")
 
var rescan = StableFrame()
assert(rescan.report(label) == nil)
assert(rescan.report(label) == label)
for _ in 0..<6 { assert(rescan.report([label[0]]) == nil) }
assert(rescan.report(label) == nil)
assert(rescan.report(label) == nil) // Never re-alert while part of the same label stays visible.
assert(rescan.report([]) == nil)
assert(rescan.report(label) == nil)
assert(rescan.report(label) == nil) // One missed frame is not a new pass.
for _ in 0..<3 { assert(rescan.report([]) == nil) }
assert(rescan.report(label) == nil)
assert(rescan.report(label) == label) // Same label, deliberately removed and presented again.
assert(rescan.report(label) == nil)
assert(rescan.report([label[0],label[0],label[1]]) == nil)
assert(LabelFrame.readingOrder([LabelObservation(value: label[0], x: 0.5, y: 0.5)]) == [label[0]])
print("Rescan warning rearm and partial-frame tests passed")
