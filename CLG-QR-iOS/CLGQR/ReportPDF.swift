import Foundation
import UIKit

enum ReportPDF {
    private static let navy = UIColor(red: 0.055, green: 0.11, blue: 0.22, alpha: 1)
    private static let blue = UIColor(red: 0.05, green: 0.40, blue: 0.76, alpha: 1)
    private static let muted = UIColor(red: 0.24, green: 0.30, blue: 0.38, alpha: 1)
    private static let light = UIColor(red: 0.94, green: 0.97, blue: 0.99, alpha: 1)

    static func make(_ report: ProjectReport) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "Báo cáo thiết bị – " + report.project,
            kCGPDFContextCreator as String: "CLG QR Kho"
        ]
        let perPage = 24
        let pageCount = max(1, (report.rows.count + perPage - 1) / perPage)
        let date = DateFormatter()
        date.locale = Locale(identifier: "vi_VN")
        date.timeZone = TimeZone(secondsFromGMT: 7 * 3600)
        date.dateFormat = "dd/MM/yyyy HH:mm:ss"
        let render = UIGraphicsPDFRenderer(bounds: bounds, format: format)
        return render.pdfData { ctx in
            for page in 0..<pageCount {
                ctx.beginPage()
                panel(ctx.cgContext, CGRect(x: 0, y: 0, width: bounds.width, height: 115), navy)
                line("CLG QR KHO", x: 34, y: 24, width: 520, font: .systemFont(ofSize: 11, weight: .semibold), color: .white)
                line("Báo cáo thiết bị theo dự án", x: 34, y: 46, width: 524, font: .systemFont(ofSize: 22, weight: .bold), color: .white)
                line(report.project, x: 34, y: 80, width: 524, font: .systemFont(ofSize: 14, weight: .semibold), color: .white)
                line("Lập lúc: " + date.string(from: report.createdAt) + " (UTC+7)", x: 34, y: 131, width: 520, font: .systemFont(ofSize: 11), color: muted)
                let metrics = [
                    ("Thiết bị", report.rows.count),
                    ("Đã gửi", report.count(.synced)),
                    ("Chờ gửi", report.count(.pending)),
                    ("Trùng trên Sheet", report.count(.conflict)),
                    ("Chỉ lưu máy", report.count(.offline))
                ]
                for (i, metric) in metrics.enumerated() {
                    let x = CGFloat(34 + i * 106)
                    panel(ctx.cgContext, CGRect(x: x, y: 153, width: 101, height: 44), light)
                    line(metric.0, x: x + 6, y: 160, width: 90, font: .systemFont(ofSize: 9), color: muted)
                    line(String(metric.1), x: x + 6, y: 175, width: 90, font: .monospacedDigitSystemFont(ofSize: 14, weight: .bold), color: navy)
                }
                let titles = ["STT", "MAC", "S/N", "Giờ quét (UTC+7)", "Trạng thái"]
                let widths: [CGFloat] = [37, 117, 132, 125, 116]
                let offsets: [CGFloat] = [34, 71, 188, 320, 445]
                panel(ctx.cgContext, CGRect(x: 34, y: 215, width: 527, height: 23), blue)
                for col in titles.indices {
                    line(titles[col], x: offsets[col] + 5, y: 221, width: widths[col] - 8, font: .systemFont(ofSize: 9.5, weight: .bold), color: .white)
                }
                let start = page * perPage
                let end = min(report.rows.count, start + perPage)
                if start == end {
                    line("Chưa có thiết bị cho dự án này.", x: 39, y: 254, width: 490, font: .systemFont(ofSize: 11), color: muted)
                }
                for i in start..<end {
                    let row = report.rows[i]
                    let y = CGFloat(238 + (i - start) * 22)
                    if (i - start).isMultiple(of: 2) { panel(ctx.cgContext, CGRect(x: 34, y: y, width: 527, height: 22), light) }
                    let values = [String(i + 1), row.mac, row.serial, date.string(from: row.scannedAt), row.state.label]
                    for col in values.indices {
                        let font: UIFont = (col == 1 || col == 2) ? .monospacedSystemFont(ofSize: 8.5, weight: .regular) : .systemFont(ofSize: 9)
                        line(values[col], x: offsets[col] + 5, y: y + 6, width: widths[col] - 8, font: font, color: navy)
                    }
                }
                panel(ctx.cgContext, CGRect(x: 34, y: 786, width: 527, height: 1), light)
                line("Dữ liệu trên iPhone hiện tại • Không gồm mật khẩu thiết bị", x: 34, y: 800, width: 430, font: .systemFont(ofSize: 9), color: muted)
                line("Trang \(page + 1)/\(pageCount)", x: 480, y: 800, width: 81, font: .systemFont(ofSize: 9, weight: .medium), color: muted)
            }
        }
    }

    private static func panel(_ g: CGContext, _ rect: CGRect, _ color: UIColor) {
        g.setFillColor(color.cgColor)
        g.fill(rect)
    }

    private static func line(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat, font: UIFont, color: UIColor) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        (value as NSString).draw(in: CGRect(x: x, y: y, width: width, height: ceil(font.lineHeight) + 2),
                                 withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}
