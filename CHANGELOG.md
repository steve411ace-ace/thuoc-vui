# Nhật ký thay đổi

## 1.2.62+66

- Lưu snapshot tên thuốc (`medicineName`) trong từng bản ghi mua thuốc để màn Mua thuốc vẫn hiển thị đúng tên thuốc ngay cả khi thuốc bị xóa khỏi tủ.
- Tự động phục hồi và lưu lại tên thuốc cho các bản ghi mua cũ bị mất liên kết khi tủ thuốc chỉ còn đúng 1 thuốc (không đoán mò nếu tủ có từ 2 thuốc trở lên).
- Cập nhật câu xác nhận xóa thuốc cho đúng thực tế: lịch nhắc và lịch sử uống sẽ bị xóa, còn lịch sử mua thuốc vẫn được giữ lại.

## 1.2.61+65

- Sửa lỗi widget không đọc được dữ liệu trên bản cài mới / targetSdk 36 (bỏ `HomeWidgetLaunchIntent.getActivity` gây crash `IllegalArgumentException` trên Android 15/16, đồng bộ trực tiếp trong `onUpdate`).
- Trạng thái rỗng trung thực cho widget: hiện "Chưa có thuốc — chạm để thêm thuốc" (chạm mở màn Thêm thuốc), ẩn nút "Đã uống lần này" khi chưa có lịch.
- Ô "Đơn giá mỗi vỉ (đ)" trong hộp thoại Ghi/Sửa lần mua tự phân tách phần nghìn bằng dấu chấm (vd `210.000`).
- Footer Cài đặt đọc đúng phiên bản thật từ ứng dụng (`1.2.61+65`).

## 1.2.60+63

- Hai thẻ KPI "Tuân thủ tuần này" và "Uống đúng giờ" trên màn Thống kê luôn cao bằng nhau.

## 1.2.59+62

- Sửa hộp thoại "Ghi lần mua": các trường cách nhau 12dp để nhãn không bị viền chèn, ô đơn giá gợi ý từ lần mua gần nhất của cùng loại thuốc.

## 1.2.58+61

- Icon app mới theo phong cách PillFlow: nền gradient hero, viên nang trắng, huy hiệu tích xanh tách khỏi viên thuốc.

## 1.2.57+60

- Thống nhất thứ tự chọn chế độ sáng/tối: cả "Chế độ" và "Giao diện widget" đều là Theo điện thoại / Sáng / Tối.

## 1.2.56+59

- Sửa lỗi chữ trạng thái bị cắt ở thẻ hero trên widget 4×2: chữ 11sp tối đa 4 dòng, vòng tiến độ 48dp, thẻ hero có thêm chỗ.
- Rút gọn câu cảnh báo sắp hết thuốc trong thẻ tiến độ.
- Thu nhỏ nút check-in "Đã uống lần này" (48dp → 40dp).

## 1.2.55+58

- Widget to hơn, lấp đầy khung 4×2: thẻ hero tự giãn theo chiều cao, vòng tiến độ 56dp, nút check-in 52dp.
- Cảnh báo sắp hết thuốc xuống dòng riêng trong thẻ tiến độ.

## 1.2.54+57

- Widget vừa gọn trong 4×2: bỏ hàng header riêng, tên app + giờ vào trong thẻ hero, vòng tiến độ 42dp.
- Căn giữa nút thêm mới (+) trong thanh điều hướng.

## 1.2.53+56

- Xóa vòng tròn avatar "TV" ở thanh trên cùng màn Hôm nay.

## 1.2.52+55

- Nới rộng widget cho hiện đủ chữ, thêm ngôn ngữ Tiếng Việt/English trong Cài đặt, bỏ lịch tháng trùng ở Thống kê, bấm ngày đổi màn Hôm nay.

## 1.2.51+54

- Widget hiện đại theo giao diện PillFlow: bỏ mặt Pip, vòng tiến độ 76px, màu theo 10 bảng màu + Custom, nút check-in bo 16dp.

## 1.2.50+53

- Thêm banner nhắc uống thuốc trong tab Hôm nay cho liều đã đến giờ, với tùy chọn nhắc lại sau 15 phút, đánh dấu đã uống hoặc đóng thông báo.

## 1.2.49+52

- Áp dụng giao diện PillFlow với bảng màu sáng/tối, thẻ bo tròn và thanh điều hướng nổi.
- Hôm nay có dải lịch 7 ngày, vòng tiến độ, lịch uống chia theo buổi và cảnh báo sắp hết thuốc.
- Form thêm thuốc có bản xem trước, chọn hình dạng và màu, điều chỉnh liều và thời điểm uống.
- Thống kê có biểu đồ đúng giờ 7 ngày và tủ thuốc với thanh tồn kho. Lịch tháng và Cài đặt có lối vào riêng.

## 1.2.48+51

- Redesign giao diện Thuốc Vui theo phong cách MediFlow:
  - Trang Hôm nay: Thanh chọn ngày cả tuần ở đầu trang; Thẻ tổng quan với chuỗi ngày liên tiếp, liều tiếp theo và vòng tròn tiến độ %; Cảnh báo sắp hết thuốc kèm nút Bổ sung; Lịch uống trong ngày chia nhóm theo buổi (BUỔI SÁNG / BUỔI TRƯA / BUỔI TỐI); Nút Hoãn 15p, Đã uống, Hoàn tác; Dòng tóm tắt cuối trang.
  - Tab Tủ thuốc mới: Tìm kiếm thuốc, bộ lọc Tất cả / Đang dùng / Sắp hết; thẻ thuốc hiển thị thanh % tồn kho đổi màu theo mức còn lại; nút Bổ sung +10, Sửa, Xóa; nút Thêm thuốc mới.
  - Tab Thống kê mới: Thẻ tổng quan tỉ lệ tuân thủ tuần, số liều đã uống trong tháng, chuỗi ngày liên tiếp; Biểu đồ cột 7 ngày tỉ lệ đúng giờ; Chi tiết % đúng giờ từng thuốc; tích hợp Lịch uống theo tháng, Danh hiệu đúng giờ và Lịch sử mua thuốc.
  - Tab Cài đặt: Nhóm Hiển thị & âm thanh (Dark Mode, Âm thanh nhắc, Rung); Nhóm Thời gian hoãn nhắc mặc định (5 / 10 / 15 / 30 phút); giữ nguyên các cài đặt khác.
  - Form Thêm thuốc mới: Tần suất (Hàng ngày / Cách ngày / Hàng tuần), số liều hiện có, nút Lưu thuốc và Hủy.

## 1.2.47+50

- Bỏ mục Sao lưu dữ liệu và chức năng khôi phục trong Cài đặt.
- Bỏ nút Xóa toàn bộ dữ liệu trong Cài đặt.
- Áp giao diện mới theo bản vẽ TapDesk mới nhất (header gradient teal, thẻ Cài đặt làm mới, thanh Sáng/Tối/Theo điện thoại thống nhất cho cả app và widget).
- Widget Sáng/Tối cập nhật theo bản vẽ mới (đồng bộ màu thanh tiến độ, khoảng cách và cỡ chữ).
