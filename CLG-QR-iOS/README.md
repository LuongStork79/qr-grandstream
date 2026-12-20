# CLG QR Kho (iPhone, iOS 16+)

Camera sau tự nhận QR/mã vạch trong khung vàng, không cần bấm chụp. Chọn dự án → quét MAC → S/N → PWD (nếu có) → lưu. App chống trùng theo dự án và giữ dữ liệu chưa gửi trên iPhone. PWD lưu cục bộ bằng CryptoKit và Keychain của iPhone có mã khóa. CSV không xuất PWD.

**Quét lô:** Chọn dự án → Mở camera quét cả tem → đưa cả 3 mã của một tem vào khung theo cùng chiều → kiểm tra S/N ở tem đầu rồi xác nhận mẫu. Sau đó chỉ cần đưa tem tiếp theo vào camera. App tự lưu, rung báo kết quả và xếp hàng đồng bộ; không chép đè MAC trùng. Thử trước trên một lô nhỏ và dùng quét từng mã cho tem khác mẫu. Để app mở khi chờ gửi; nếu mất mạng, app sẽ thử lại khi đang mở và lần sau quay lại. Apple Vision đọc nhiều barcode trong một khung, nhưng còn phụ thuộc tem và điều kiện camera thật.

Google Sheets là tùy chọn; xem [hướng dẫn kết nối](GoogleSheets/CAI-DAT.md). Khi anh bật cài đặt này, PWD gửi qua HTTPS và hiển thị dạng đọc được trong Sheet riêng tư. Không thử bằng PWD thật trước khi kiểm tra quyền chia sẻ.

## Chạy thử trên iPhone
Mở `CLGQR.xcodeproj` trên Mac, chọn Team và iPhone thật rồi Run. Hoặc dùng IPA chưa ký từ GitHub Actions với phương thức ký hợp lệ. Không có khóa ký hay khóa đồng bộ trong kho mã.

Kiểm tra với tem giả: cấp quyền camera, lần lượt đưa từng mã vào khung, xác nhận thiết bị, quét MAC trùng trong cùng dự án, ngắt mạng thử lưu rồi kết nối lại. Kiểm tra PWD và các giá trị có số 0 đầu trong tab Google Sheets. Thiết bị cũ từ bản offline không tự chuyển vào dự án mới.


## Màn hình quét lô
Luồng thao tác tham chiếu [GWN của Grandstream](https://documentation.grandstream.com/knowledge-base/gwn-management-platforms-user-guide/#add-a-device-to-gdms-networking): camera toàn màn hình, đưa tem vào khung, nút đèn và lối quét từng mã. CLG QR Kho giữ dự án, S/N và đồng bộ vào Sheet đã kết nối; không thêm thiết bị vào dịch vụ GWN. Trong phiên quét, màn hình không tự khóa khi app đang hiện. Tắt chế độ quét hoặc rời app để trở lại cách khóa màn hình trước đó. Giữ chữ trên tem cùng chiều để vị trí S/N và PWD không bị đảo.

## Giao diện và báo cáo dự án
Bốn tab Tổng quan, Thiết bị, Báo cáo, Cài đặt. Chọn hoặc nhập dự án, tìm theo MAC/S/N, lọc trạng thái và đổi thứ tự. Mục Báo cáo xuất PDF nhiều trang hoặc CSV chi tiết từ những bản ghi có trên iPhone này trong dự án đang chọn. Giờ quét hiển thị UTC+7 trong PDF, còn CSV ghi UTC. Trạng thái gửi được đối chiếu với Sheet đang cấu hình; báo cáo không bao gồm PWD, không lấy dữ liệu của các máy khác trực tiếp từ Sheet. Khi nhận báo cáo, dùng Microsoft Excel Import CSV/Text và chọn cột S/N là Text nếu cần giữ số 0 đầu.
