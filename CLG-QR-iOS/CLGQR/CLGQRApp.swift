import Foundation
import SwiftUI
import UIKit

@main struct CLGQRApp: App {
    var body: some Scene { WindowGroup { InventoryView() } }
}

struct InventoryView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var records: [DeviceRecord] = []
    @State private var mac: String?
    @State private var serial = ""
    @State private var mode: Mode = .mac
    @State private var camera = false
    @State private var notice = ""
    @State private var canWrite = true
    @State private var readyAfter = Date.distantPast
    @State private var exportURL: URL?

    private enum Mode { case mac, awaitSerial, serial, review }
    private var database: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("CLGQR", isDirectory: true).appendingPathComponent("inventory.json")
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Quét thiết bị") {
                    if camera && scenePhase == .active {
                        GeometryReader { proxy in
                            ScannerCamera(onCodes: scan, onError: { notice = $0; camera = false })
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(.yellow, lineWidth: 2)
                                        .frame(width: proxy.size.width * 0.76, height: 62)
                                        .allowsHitTesting(false)
                                }
                        }
                        .frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(mode == .mac ? "Đưa mã MAC vào khung vàng." : "Chỉ đưa mã S/N vào khung vàng, không đưa mã PWD.")
                            .font(.footnote)
                    }
                    if let mac { LabeledContent("MAC", value: mac) }
                    switch mode {
                    case .mac:
                        if !camera { Button("Mở camera quét MAC") { camera = true } }
                    case .awaitSerial:
                        Button("Mở camera quét S/N") {
                            mode = .serial
                            readyAfter = Date().addingTimeInterval(1)
                            notice = ""
                            camera = true
                        }
                    case .serial:
                        if !camera { Button("Mở lại camera quét S/N") { camera = true } }
                    case .review:
                        TextField("Serial", text: $serial)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                        Text("Đối chiếu số trên màn hình với dòng S/N trên tem trước khi lưu.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Đúng S/N, lưu thiết bị", action: save)
                            .disabled(!canWrite || LabelCode.serial("SN:" + serial) == nil)
                        Button("Quét lại S/N") {
                            serial = ""
                            mode = .awaitSerial
                        }
                    }
                    if mode != .mac || camera {
                        Button("Bắt đầu lại", action: reset)
                    }
                    if !notice.isEmpty {
                        Text(notice).font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section {
                    if records.isEmpty { Text("Chưa có thiết bị").foregroundStyle(.secondary) }
                    ForEach(records) { device in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(device.mac).font(.system(.body, design: .monospaced))
                            Text("S/N: \(device.serial)").font(.subheadline)
                            Text(device.scannedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Chia sẻ file CSV", systemImage: "square.and.arrow.up") }
                    } else if !records.isEmpty {
                        Button("Tạo file CSV", action: prepareExport)
                    }
                } header: {
                    Text("Đã lưu trên iPhone • \(records.count)")
                } footer: {
                    Text("App không gửi dữ liệu lên mạng. Chỉ chia sẻ CSV khi anh chọn nơi nhận.")
                }
            }
            .navigationTitle("CLG QR Kho")
            .onAppear(perform: load)
        }
    }

    private func scan(_ raw: [String]) {
        guard camera, Date() >= readyAfter else { return }
        // Ignore ambiguous frames, even when more than one code validates.
        let unique = Array(Set(raw))
        guard unique.count == 1, let code = unique.first else { return }
        switch mode {
        case .mac:
            guard let value = LabelCode.mac(code) else { return }
            if records.contains(where: { $0.mac == value }) {
                notice = "MAC \(value) đã có trong danh sách."
                camera = false
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            }
            mac = value
            mode = .awaitSerial
        case .serial:
            guard let value = LabelCode.serial(code), LabelCode.mac(value) != mac else { return }
            serial = value
            mode = .review
        default: return
        }
        camera = false
        notice = ""
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func reset() {
        mac = nil; serial = ""; mode = .mac; camera = false
        readyAfter = .distantPast; notice = ""
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: database.path) else { return }
        do {
            records = try JSONDecoder().decode([DeviceRecord].self, from: Data(contentsOf: database))
        } catch {
            canWrite = false
            notice = "Không đọc được dữ liệu cũ. Tạm khóa lưu để tránh ghi đè."
        }
    }

    private func save() {
        guard canWrite, let mac, let value = LabelCode.serial("SN:" + serial), LabelCode.mac(value) != mac,
              !records.contains(where: { $0.mac == mac }) else { return }
        let next = [DeviceRecord(mac: mac, serial: value, scannedAt: Date())] + records
        do {
            try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: database, options: [.atomic, .completeFileProtection])
            records = next
            exportURL = nil
            reset()
            notice = "Đã lưu. Mở camera để quét thiết bị tiếp theo."
        } catch {
            notice = "Chưa lưu được thiết bị. Hãy thử lại."
        }
    }

    private func prepareExport() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CLG-Grandstream-\(UUID().uuidString.prefix(8)).csv")
        do {
            try Data(InventoryFile.csv(records).utf8).write(to: url, options: [.atomic, .completeFileProtection])
            exportURL = url
        } catch { notice = "Chưa tạo được file CSV." }
    }
}
