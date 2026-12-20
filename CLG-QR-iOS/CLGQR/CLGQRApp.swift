import Foundation
import AVFoundation
import LocalAuthentication
import UniformTypeIdentifiers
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
    @AppStorage("clg.activeProject") private var activeProject = ""
    @AppStorage("clg.sheetEndpoint") private var sheetEndpoint = ""
    @State private var scanningProject: String?
    @State private var pwd = ""
    @State private var sheetSettings = false
    @State private var syncRunning = false
    @State private var syncNotice = ""
    @State private var visiblePWD: String?
    @State private var revealAlert = false
    @State private var mode: Mode = .mac
    @State private var camera = false
    @AppStorage("clg.batchLayouts") private var layoutsData = Data()
    @State private var batchProject: String?
    @State private var batchPresented = false
    @State private var torchEnabled = false
    @State private var torchAvailable = false
    @State private var previousIdleTimer: Bool?
    @State private var manualAfterClose = false
    @State private var batchLayout: LabelLayout?
    @State private var batchReview: [String] = []
    @State private var proposedSerialSlot: Int?
    @State private var frameGate = StableFrame()
    @State private var batchSaved = 0
    @State private var batchDuplicates = 0
    @State private var duplicateMAC: String?
    @State private var batchNotice = ""
    @State private var notice = ""
    @State private var canWrite = true
    @State private var readyAfter = Date.distantPast
    @State private var exportURL: URL?

    private enum Mode { case mac, awaitSerial, serial, awaitPWD, pwd, review }
    private var database: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("CLGQR", isDirectory: true).appendingPathComponent("inventory.json")
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Dự án") {
                    TextField("Tên hoặc mã dự án", text: $activeProject)
                        .disabled(scanningProject != nil || batchProject != nil)
                    let names = Array(Set(records.compactMap(\.project))).sorted()
                    if scanningProject == nil && batchProject == nil && !names.isEmpty {
                        Menu("Chọn dự án đã lưu") {
                            ForEach(names, id: \.self) { name in
                                Button(name) { activeProject = name }
                            }
                        }
                    }
                }
                Section("Quét liên tục cả tem") {
                    Button("Mở camera quét cả tem") { startBatch() }
                        .disabled(camera || scanningProject != nil || !canWrite)
                    if !batchNotice.isEmpty { Text(batchNotice).font(.footnote) }
                }
                Section("Quét từng mã (dự phòng)") {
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
                        Text(scanHint)
                            .font(.footnote)
                    }
                    if let mac { LabeledContent("MAC", value: mac) }
                    switch mode {
                    case .mac:
                        if !camera && batchProject == nil {
                            Button("Mở camera quét MAC") {
                                guard let project = ProjectName.parse(activeProject) else {
                                    notice = "Nhập tên dự án trước khi quét."
                                    return
                                }
                                scanningProject = project
                                notice = ""
                                camera = true
                            }
                        }
                    case .awaitSerial:
                        Button("Mở camera quét S/N") {
                            mode = .serial
                            readyAfter = Date().addingTimeInterval(1)
                            notice = ""
                            camera = true
                        }
                    case .serial:
                        if !camera { Button("Mở lại camera quét S/N") { camera = true } }
                    case .awaitPWD:
                        Button("Mở camera quét PWD") {
                            mode = .pwd
                            readyAfter = Date().addingTimeInterval(1)
                            camera = true
                        }
                        Button("Tem không có PWD") { mode = .review }
                    case .pwd:
                        if !camera { Button("Mở lại camera quét PWD") { camera = true } }
                    case .review:
                        TextField("Serial", text: $serial)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                        SecureField("PWD (nếu có)", text: $pwd)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("Đối chiếu S/N và chắc chắn anh đã quét đúng dòng PWD trước khi lưu.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Lưu thiết bị", action: save)
                            .disabled(!canWrite || LabelCode.serial("SN:" + serial) == nil)
                        Button("Quét lại S/N") {
                            serial = ""; pwd = ""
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

                Section("Google Sheets") {
                    Button("Kết nối Google Sheet") { sheetSettings = true }
                    if !sheetEndpoint.isEmpty {
                        let waiting = records.filter { $0.project != nil && $0.syncedEndpoint != sheetEndpoint && $0.conflictEndpoint != sheetEndpoint }.count
                        let conflicts = records.filter { $0.conflictEndpoint == sheetEndpoint }.count
                        Text("Chờ gửi: " + String(waiting) + " · Trùng trên Sheet: " + String(conflicts)).font(.footnote)
                        Button(syncRunning ? "Đang đồng bộ…" : "Đồng bộ thiết bị chưa gửi") { Task { await sync() } }
                            .disabled(syncRunning)
                    }
                    if !syncNotice.isEmpty { Text(syncNotice).font(.footnote) }
                }
                Section {
                    if records.isEmpty { Text("Chưa có thiết bị").foregroundStyle(.secondary) }
                    ForEach(records) { device in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(device.mac).font(.system(.body, design: .monospaced))
                            Text(device.projectName).font(.subheadline)
                            Text("S/N: \(device.serial)").font(.subheadline)
                            if device.protectedPWD != nil {
                                Button("Xem PWD") { Task { await reveal(device) } }.buttonStyle(.borderless)
                            }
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
                    Text("CSV không có PWD. Nếu đã kết nối, PWD được ghi dạng đọc được trong Google Sheet của anh.")
                }
            }
            .navigationTitle("CLG QR Kho")
            .onAppear(perform: load)
            .task { await retryQueueWhileActive() }
            .fullScreenCover(isPresented: $batchPresented, onDismiss: finishBatchDismiss) {
                batchScreen
            }
            .sheet(isPresented: $sheetSettings) {
                ConnectionSettings(endpoint: $sheetEndpoint) { Task { await sync() } }
            }
            .alert("PWD thiết bị", isPresented: $revealAlert) {
                Button("Đóng") { visiblePWD = nil }
            } message: {
                Text(visiblePWD ?? "")
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background {
                    visiblePWD = nil; revealAlert = false; frameGate = StableFrame(); torchEnabled = false
                }
                setScanAwake(phase == .active && batchPresented)
                if phase == .active && !sheetEndpoint.isEmpty && !records.isEmpty { Task { await sync() } }
            }
        }
    }

    private var batchScreen: some View {
        NavigationStack {
            VStack(spacing: 10) {
                batchStats
                if !batchReview.isEmpty {
                    batchCalibration
                } else {
                    batchCameraView
                }
                Text(batchNotice.isEmpty ? "Đưa từng tem vào khung theo cùng một chiều." : batchNotice)
                    .font(.callout)
                    .frame(maxWidth: .infinity, minHeight: 43)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
                HStack(spacing: 20) {
                    if batchReview.isEmpty, batchLayout != nil {
                        Button("Đổi mẫu tem", action: resetLayout)
                    }
                    Button("Quét từng mã") {
                        manualAfterClose = true
                        stopBatch()
                    }
                }
                .font(.footnote)
                .padding(.bottom, 7)
            }
            .padding(.horizontal, 10)
            .navigationTitle(batchProject ?? "Quét cả tem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Xong", action: stopBatch) }
                if torchAvailable && batchReview.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            torchEnabled.toggle()
                        } label: {
                            Image(systemName: torchEnabled ? "flashlight.on.fill" : "flashlight.off.fill")
                        }
                        .accessibilityLabel(torchEnabled ? "Tắt đèn" : "Bật đèn")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await retryQueueWhileActive() }
        .onAppear { setScanAwake(scenePhase == .active) }
        .onDisappear { setScanAwake(false) }
    }

    private var batchStats: some View {
        let waiting = records.filter {
            $0.project?.lowercased() == batchProject?.lowercased() && $0.project != nil &&
            $0.syncedEndpoint != sheetEndpoint && $0.conflictEndpoint != sheetEndpoint
        }.count
        let counts = sheetEndpoint.isEmpty ? "Chưa nối Sheet" : "Chờ gửi: " + String(waiting)
        return HStack {
            Text("Đã lưu: " + String(batchSaved))
            Spacer()
            Text("Trùng: " + String(batchDuplicates))
            Spacer()
            Text(counts)
        }
        .font(.footnote.monospacedDigit())
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }

    private var batchCameraView: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Color.black
                if scenePhase == .active {
                    ScannerCamera(wholeLabel: true, torchEnabled: torchEnabled, onCodes: receiveFrame, onError: {
                        let message = $0
                        stopBatch()
                        batchNotice = message
                    })
                    RoundedRectangle(cornerRadius: 14).stroke(.yellow, lineWidth: 2)
                        .frame(width: proxy.size.width * 0.86, height: proxy.size.height * 0.86)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                }
                if let duplicateMAC {
                    Label("MAC trùng: " + duplicateMAC, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(.red, in: Capsule())
                        .padding(.top, 8)
                        .accessibilityHint("Thiết bị đã có trong dự án này. Không lưu thêm.")
                        .allowsHitTesting(false)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var batchCalibration: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let macIndex = LabelFrame.macSlot(batchReview) {
                Text("Xác nhận mẫu tem").font(.headline)
                if let value = LabelCode.mac(batchReview[macIndex]) {
                    LabeledContent("MAC", value: value)
                }
                if let slot = proposedSerialSlot, batchReview.indices.contains(slot) {
                    LabeledContent("S/N dự kiến", value: batchReview[slot])
                    Text("Đối chiếu S/N trên tem. Giữ tem cùng chiều cho các máy tiếp theo.")
                        .font(.footnote)
                    Button("Đổi vị trí S/N và PWD") {
                        proposedSerialSlot = batchReview.indices.first { $0 != macIndex && $0 != slot }
                    }
                    Button("Xác nhận mẫu và tự lưu") { confirmLayout() }
                        .buttonStyle(.borderedProminent)
                        .disabled(LabelFrame.parse(batchReview, using: LabelLayout(macIndex: macIndex, serialIndex: slot)) == nil)
                }
                Button("Bỏ tem này, quét lại") { batchReview = []; proposedSerialSlot = nil }
            }
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @MainActor private func retryQueueWhileActive() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            if Task.isCancelled { return }
            if scenePhase == .active && !sheetEndpoint.isEmpty && records.contains(where: {
                $0.project != nil && $0.syncedEndpoint != sheetEndpoint && $0.conflictEndpoint != sheetEndpoint
            }) { await sync() }
        }
    }

    private func setScanAwake(_ enabled: Bool) {
        if enabled && previousIdleTimer == nil {
            previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        } else if !enabled, let previous = previousIdleTimer {
            UIApplication.shared.isIdleTimerDisabled = previous
            previousIdleTimer = nil
        }
    }

    private func resetLayout() {
        batchLayout = nil
        frameGate = StableFrame()
        duplicateMAC = nil
        batchNotice = "Đưa tem mới vào khung và xác nhận lại vị trí S/N."
    }

    private func startBatch() {
        guard let project = ProjectName.parse(activeProject) else {
            batchNotice = "Nhập tên dự án trước khi quét."; return
        }
        batchProject = project
        manualAfterClose = false
        torchEnabled = false
        torchAvailable = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)?.hasTorch == true
        let layouts = (try? JSONDecoder().decode([String: LabelLayout].self, from: layoutsData)) ?? [:]
        batchLayout = layouts[project.lowercased()]
        frameGate = StableFrame()
        batchSaved = 0
        batchDuplicates = 0
        duplicateMAC = nil
        batchNotice = batchLayout == nil ?
            "Đưa cả 3 mã của một tem vào khung. Chỉ cần xác nhận mẫu đầu tiên." :
            "Đưa lần lượt từng tem vào khung theo cùng chiều. App tự lưu và tự gửi."
        batchPresented = true
    }

    private func stopBatch() {
        batchPresented = false
        setScanAwake(false)
        torchEnabled = false
        batchProject = nil
        batchReview = []
        proposedSerialSlot = nil
        frameGate = StableFrame()
        duplicateMAC = nil
        batchNotice = "Đã lưu " + String(batchSaved) + " thiết bị trong phiên. Có thể mở lại camera bất kỳ lúc nào."
    }

    private func finishBatchDismiss() {
        if batchProject != nil { stopBatch() }
        if manualAfterClose {
            manualAfterClose = false
            guard let project = ProjectName.parse(activeProject) else { return }
            scanningProject = project
            mode = .mac
            camera = true
        }
    }

    private func receiveFrame(_ values: [String]) {
        guard let project = batchProject, batchReview.isEmpty, let current = frameGate.report(values) else { return }
        guard let macIndex = LabelFrame.macSlot(current) else {
            batchNotice = "Chưa xác định được MAC. Chỉ để một tem có 3 mã trong khung."
            return
        }
        if let mac = LabelCode.mac(current[macIndex]), records.contains(where: { $0.id == project.lowercased() + "|" + mac }) {
            reportBatchDuplicate(mac)
            return
        }
        duplicateMAC = nil
        if let layout = batchLayout, let row = LabelFrame.parse(current, using: layout) {
            persistBatch(row, project: project)
            return
        }
        batchReview = current
        proposedSerialSlot = LabelFrame.suggestedSerial(current, macSlot: macIndex)
        batchNotice = "Kiểm tra thứ tự mã trước khi lưu. Nếu tem khác mẫu, có thể quét từng mã."
    }

    private func confirmLayout() {
        guard let project = batchProject, let macIndex = LabelFrame.macSlot(batchReview),
              let serialIndex = proposedSerialSlot else { return }
        let layout = LabelLayout(macIndex: macIndex, serialIndex: serialIndex)
        guard let row = LabelFrame.parse(batchReview, using: layout) else { return }
        var layouts = (try? JSONDecoder().decode([String: LabelLayout].self, from: layoutsData)) ?? [:]
        layouts[project.lowercased()] = layout
        if let data = try? JSONEncoder().encode(layouts) { layoutsData = data }
        batchLayout = layout
        batchReview = []
        proposedSerialSlot = nil
        persistBatch(row, project: project)
    }

    private func reportBatchDuplicate(_ mac: String) {
        batchDuplicates += 1
        duplicateMAC = mac
        batchNotice = "Thiết bị đã có trong dự án này. Không lưu thêm."
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        UIAccessibility.post(notification: .announcement, argument: "MAC trùng. Không lưu thêm.")
    }

    private func persistBatch(_ row: LabelFrame.Triplet, project: String) {
        guard canWrite else { stopBatch(); return }
        if records.contains(where: { $0.id == project.lowercased() + "|" + row.mac }) {
            reportBatchDuplicate(row.mac)
            return
        }
        do {
            let box = try Secrets.protect(row.pwd)
            try store([DeviceRecord(mac: row.mac, serial: row.serial, scannedAt: Date(), project: project, protectedPWD: box)] + records)
            batchSaved += 1
            exportURL = nil
            batchNotice = "Đã lưu " + row.mac + ". Đưa tem tiếp theo vào khung."
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if !sheetEndpoint.isEmpty && !syncRunning { Task { await sync() } }
        } catch {
            stopBatch()
            batchNotice = "Chưa lưu tem. Kiểm tra dung lượng và mã khóa iPhone rồi thử lại."
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private var scanHint: String {
        switch mode {
        case .mac: return "Đưa mã MAC vào khung vàng."
        case .serial: return "Chỉ đưa mã S/N vào khung vàng."
        case .pwd: return "Chỉ đưa mã PWD vào khung vàng."
        default: return ""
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
            guard let project = scanningProject else { return }
            if records.contains(where: { $0.id == project.lowercased() + "|" + value }) {
                notice = "MAC \(value) đã có trong danh sách."
                camera = false
                scanningProject = nil
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            }
            mac = value
            mode = .awaitSerial
        case .serial:
            guard let value = LabelCode.serial(code), LabelCode.mac(value) != mac else { return }
            serial = value
            mode = .awaitPWD
        case .pwd:
            let value = code.replacingOccurrences(of: #"^(?i:PWD|PASSWORD)\s*[:=]\s*"#, with: "", options: .regularExpression)
            guard validPWD(value), value != serial, LabelCode.mac(value) != mac else { return }
            pwd = value
            mode = .review
        default: return
        }
        camera = false
        notice = ""
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func reset() {
        mac = nil; serial = ""; pwd = ""; mode = .mac; camera = false; scanningProject = nil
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

    private func validPWD(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 128 && value.rangeOfCharacter(from: .controlCharacters) == nil
    }

    private func store(_ next: [DeviceRecord]) throws {
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: database, options: [.atomic, .completeFileProtection])
        records = next
    }

    private func save() {
        guard canWrite, let mac, let project = scanningProject,
              let value = LabelCode.serial("SN:" + serial), LabelCode.mac(value) != mac,
              !records.contains(where: { $0.id == project.lowercased() + "|" + mac }) else { return }
        guard pwd.isEmpty || validPWD(pwd) else { notice = "PWD không hợp lệ. Kiểm tra lại tem."; return }
        do {
            let encrypted = pwd.isEmpty ? nil : try Secrets.protect(pwd)
            try store([DeviceRecord(mac: mac, serial: value, scannedAt: Date(), project: project, protectedPWD: encrypted)] + records)
            exportURL = nil
            reset()
            notice = "Đã lưu trên iPhone."
            if !sheetEndpoint.isEmpty { Task { await sync() } }
        } catch {
            notice = "Chưa lưu được. Nếu có PWD, cần cài mã khóa cho iPhone."
        }
    }

    @MainActor private func reveal(_ record: DeviceRecord) async {
        guard let encrypted = record.protectedPWD else { return }
        let auth = LAContext()
        guard auth.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            notice = "Cài mã khóa iPhone để xem PWD."; return
        }
        do {
            guard try await auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Xem PWD của thiết bị"), scenePhase == .active else { return }
            visiblePWD = try Secrets.reveal(encrypted)
            revealAlert = true
        } catch { }
    }

    @MainActor private func sync() async {
        guard !syncRunning, canWrite, let endpoint = SheetConfig.url(sheetEndpoint) else { return }
        let secretName = "sheet-token:" + endpoint.absoluteString
        guard let secret = try? Secrets.read(secretName), let token = String(data: secret, encoding: .utf8),
              SheetConfig.validToken(token) else { syncNotice = "Thiếu khóa gửi dữ liệu. Mở Kết nối Google Sheet."; return }
        syncRunning = true
        defer { syncRunning = false }
        let iso = ISO8601DateFormatter()
        var total = 0
        var alreadyOnSheet = 0
        while let record = records.last(where: {
            $0.project != nil && $0.syncedEndpoint != endpoint.absoluteString && $0.conflictEndpoint != endpoint.absoluteString
        }) {
            do {
                guard SheetConfig.url(sheetEndpoint) == endpoint else { break }
                let plain = try record.protectedPWD.map { try Secrets.reveal($0) }
                let row = SheetSync.Row(project: record.projectName, mac: record.mac, serial: record.serial,
                                        scannedAt: iso.string(from: record.scannedAt), pwd: plain)
                let wasAlreadyOnSheet = try await SheetSync.send(row, to: endpoint, token: token)
                guard let index = records.firstIndex(where: { $0.id == record.id }) else { break }
                var next = records
                next[index].syncedEndpoint = endpoint.absoluteString
                try store(next)
                if wasAlreadyOnSheet { alreadyOnSheet += 1 } else { total += 1 }
            } catch ScanFailure.duplicate {
                guard let index = records.firstIndex(where: { $0.id == record.id }) else { break }
                var next = records
                next[index].conflictEndpoint = endpoint.absoluteString
                do { try store(next) } catch { syncNotice = "Chưa cập nhật được trạng thái đồng bộ."; return }
                continue
            } catch {
                syncNotice = "Chưa đồng bộ hết. Dữ liệu vẫn ở iPhone; kiểm tra mạng, link và khóa gửi rồi thử lại."
                return
            }
        }
        let conflicts = records.filter { $0.conflictEndpoint == endpoint.absoluteString }.count
        let summary = total == 0 ? "Không còn thiết bị mới chờ gửi." : "Đã đồng bộ " + String(total) + " thiết bị."
        let notice = alreadyOnSheet == 0 ? summary : summary + " " + String(alreadyOnSheet) + " dòng giống hệt đã có trên Sheet, không ghi lại."
        syncNotice = conflicts == 0 ? notice : notice + " Có " + String(conflicts) + " MAC trùng trên Sheet, không ghi đè."
    }

    private func prepareExport() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CLG-Grandstream-\(UUID().uuidString.prefix(8)).csv")
        do {
            try Data(InventoryFile.csv(records).utf8).write(to: url, options: [.atomic, .completeFileProtection])
            exportURL = url
        } catch { notice = "Chưa tạo được file CSV." }
    }
}

struct ConnectionSettings: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var endpoint: String
    let onSaved: () -> Void
    @State private var draftURL = ""
    @State private var token = ""
    @State private var checked = false
    @State private var status = ""
    @State private var inFlight = false
    @State private var showNewKey = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Địa chỉ Apps Script") {
                    TextField("https://script.google.com/macros/s/…/exec", text: $draftURL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    SecureField("Khóa gửi dữ liệu (SYNC_TOKEN)", text: $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Tạo khóa mới") { token = SheetConfig.generateToken(); showNewKey = true }
                    if showNewKey {
                        Button("Sao chép khóa để đặt trong Apps Script") {
                            do {
                                UIPasteboard.general.setItems([[UTType.plainText.identifier: token]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(90)])
                            }
                            showNewKey = false
                        }
                    }
                }
                Section("Quyền đọc PWD") {
                    Toggle("Tôi xác nhận chỉ chia sẻ Sheet với người được phép xem PWD", isOn: $checked)
                    Text("PWD trên Sheet đọc được như bình thường. Không bật quyền công khai hoặc chia sẻ qua liên kết.")
                        .font(.footnote)
                }
                Button(inFlight ? "Đang kiểm tra…" : "Kiểm tra và kết nối") { Task { await activate() } }
                    .disabled(!checked || inFlight)
                if !status.isEmpty { Text(status).font(.footnote) }
                if !endpoint.isEmpty {
                    Button("Ngừng đồng bộ", role: .destructive) { endpoint = ""; dismiss() }
                }
            }
            .navigationTitle("Google Sheets")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
            .onAppear { draftURL = endpoint }
        }
    }

    @MainActor private func activate() async {
        guard let url = SheetConfig.url(draftURL), SheetConfig.validToken(token) else {
            status = "Cần link /exec của Google và khóa 43 ký tự."; return
        }
        let secret = token
        inFlight = true
        defer { inFlight = false }
        do {
            _ = try await SheetSync.send(nil, to: url, token: secret)
            try Secrets.write("sheet-token:" + url.absoluteString, Data(secret.utf8))
            endpoint = url.absoluteString
            token = ""
            onSaved()
            dismiss()
        } catch { status = "Chưa kết nối được. Kiểm tra khóa, quyền Apps Script, ID Sheet và mã khóa iPhone." }
    }
}
