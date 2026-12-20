# Kết nối CLG QR Kho 0.2 với Google Sheets riêng tư

Vào Google Sheets bằng tài khoản chủ Sheet. Dùng **một Sheet mới, quyền Truy cập chung: Bị hạn chế** để thử. Chỉ người được cấp quyền xem Sheet mới được xem các dòng và cột PWD. Không dùng “Bất kỳ ai có đường liên kết”, không xuất bản Sheet và không thử với mật khẩu thật trước khi kiểm tra quyền.

1. Trong Sheet chọn **Tiện ích mở rộng → Apps Script**. Dán nội dung [Code.gs](Code.gs), lưu. Trong mục **Dịch vụ** của trình chỉnh sửa bấm **+**, thêm **Google Sheets API** (mã dịch vụ `Sheets`). Dịch vụ này ghi ô theo chế độ RAW, để PWD không biến thành công thức và không mất số 0 đầu.
2. Trong iPhone mở app → **Kết nối Google Sheet → Tạo khóa mới → Sao chép khóa**. Trong Apps Script → **Project Settings → Script Properties** đặt ba thuộc tính:
   - `SHEET_ID`: phần nằm giữa `/d/` và `/edit` trong địa chỉ Sheet.
   - `SYNC_TOKEN`: khóa vừa tạo. Không gửi trong chat, không đặt vào URL, không commit lên GitHub.
   - `ALLOW_READABLE_PWD`: giá trị `YES` chỉ khi anh chấp nhận lưu PWD đọc được trong Sheet riêng tư.
3. **Deploy → New deployment → Web app**. Chọn **Execute as: Me**. Chọn quyền gọi web app là **Anyone** nếu chính sách Workspace cho phép. Đây chỉ là quyền gọi cổng ghi, **không phải quyền xem Sheet**: server từ chối yêu cầu không có khóa, không cung cấp API đọc và không trả lại PWD. Không thay đổi quyền chia sẻ của Sheet. Nếu quản trị Workspace không cho phép, dừng và dùng một phương án được tổ chức phê duyệt; không đổi quyền để lách chính sách.
4. Sao chép URL kết thúc `/exec` vào app, nhập cùng khóa và xác nhận cảnh báo quyền đọc. Nhấn **Kiểm tra và kết nối**. Lần ghi đầu tạo tab riêng `CLG_ThietBi`, không sửa các tab cũ.
5. Tạo dự án thử, quét bằng tem giả, xem năm cột trong Sheet. Mở Sheet ở cửa sổ chưa đăng nhập để xác nhận người ngoài không xem được. Không gửi ảnh có PWD cho hỗ trợ.

Đồng bộ tự chạy khi lưu nếu đã kết nối; có nút thử lại khi mất mạng. App không ghi đè dòng trùng dự án + MAC. PWD không có trong file CSV của app, nhưng **đọc được trực tiếp trên Sheet**, kể cả với người chỉ có quyền xem. Chỉ dùng cho thiết bị được phép quản lý. Đổi mật khẩu mặc định khi đưa thiết bị vào vận hành và dùng kho mật khẩu của công ty nếu phải lưu thông tin truy cập đang sử dụng. Đổi khóa kết nối khi thiết bị/nhân sự không còn được phép gửi dữ liệu; việc đổi khóa không thay thế việc thu hồi quyền xem Sheet.
