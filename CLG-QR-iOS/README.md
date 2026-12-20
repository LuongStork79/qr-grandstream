# CLG QR Kho (iPhone, iOS 16+)
Camera sau tự nhận QR/mã vạch trong khung vàng, không cần chụp ảnh. Quét MAC, sau đó chỉ nhắm vào mã S/N riêng trên tem. Xác nhận S/N trước khi lưu. Không dùng luồng quét ba mã có PWD. Bản này lưu MAC, S/N và thời gian trên máy, báo MAC trùng và xuất CSV; chưa đồng bộ Google Sheets. Không lưu ảnh, không yêu cầu mật khẩu và không tự gửi dữ liệu ra mạng.

## Thử bằng Xcode trên iPhone
Mở `CLGQR.xcodeproj` trên macOS, chọn target CLGQR → Signing & Capabilities → Team, chọn iPhone rồi Run. Có thể dùng Apple Account cá nhân để thử trên thiết bị của mình; Apple giới hạn thời hạn hồ sơ ký miễn phí. Nếu mã định danh trùng, sửa `PRODUCT_BUNDLE_IDENTIFIER` trong `CLGQR/App.xcconfig`.

## Nghiệm thu trên máy thật
1. Cho phép Camera → hướng vào mã MAC riêng → app đọc không cần bấm chụp.
2. Chọn quét S/N, chỉ hướng vào dòng S/N; đối chiếu số và xác nhận. Tem chứa nhiều mã: che mã PWD hoặc đưa riêng S/N vào khung.
3. Quét lại MAC lần nữa → app phải báo trùng. Mở lại app → bản ghi vẫn còn. Tạo và chia sẻ CSV → chỉ có ba cột.
4. Thử từ chối Camera → có hướng dẫn cấp quyền trong Cài đặt.
5. Nếu tem thật không đọc được, kiểm tra mã vạch đang dùng và đối chiếu định dạng S/N. Không đưa mã PWD vào khung.

Lệnh test phần xử lý dữ liệu trên Mac: `swiftc CLGQR/Inventory.swift Tests/main.swift -o /tmp/clg-qr-tests && /tmp/clg-qr-tests`.

IPA chưa ký chỉ là gói build, không cài trực tiếp. Dùng phương thức ký hợp lệ của Apple cho thiết bị hoặc kênh phân phối tương ứng.
