# Maintenance Curtain

Tool **màn bảo trì / privacy screen** cho remote support (TeamViewer, UltraViewer, AnyDesk...).
Khi bạn remote sang máy khách, chạy tool này **trên máy khách** để che màn hình phía khách
bằng một màn "đang bảo trì", đồng thời khóa phím + chuột của khách — còn **bạn vẫn thao tác
từ xa bình thường**.

> Dùng cho trường hợp **khách đã đồng ý** cho bạn remote vào để xử lý máy. Tool luôn có cơ
> chế tự khôi phục để không bao giờ kẹt khách khỏi máy của chính họ.

---

## Cơ chế (tại sao khách thấy đen mà mình vẫn làm được)

1. **Lớp phủ đen toàn màn hình**, kiểu *click-through* (chuột remote đi xuyên qua, thao tác
   thẳng lên desktop thật bên dưới).
2. **Loại khỏi ảnh chụp/quay màn** — dùng API chuẩn của Windows
   `SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)`:
   - **Màn hình vật lý của khách** → thấy màn đen "đang bảo trì".
   - **Bạn (xem qua remote)** → thấy desktop thật để làm việc.
   - *Yêu cầu Windows 10 phiên bản 2004 (build 19041) trở lên.*
3. **Hook bàn phím/chuột cấp thấp**: chỉ chặn input **vật lý** của khách; input **từ xa
   (injected)** từ TeamViewer/UltraViewer được cho đi qua → bạn gõ/click vẫn chạy.

## An toàn (không bao giờ kẹt khách)

- **Hotkey mở khóa** bí mật (mặc định `Ctrl+Alt+Shift+F12`, nhấn **5 lần**) — mở được từ
  **CẢ 2 phía**: bạn gõ qua remote, **hoặc** người ngồi tại máy khách gõ trực tiếp. Dùng khi
  TeamViewer/UltraViewer rớt mạng giữa chừng.
- Tùy chọn **hiện gợi ý phím thoát** ngay trên màn đen (để khách biết bấm gì khi mất remote) —
  mặc định tắt để giữ bí mật; bật trong panel hoặc đặt `ShowUnlockHint=1`.
- **Tự mở khóa** sau thời gian tối đa (mặc định 120 phút).
- **Tự mở khóa** khi không còn thao tác từ xa quá X giây (mặc định 180s) — phòng khi bạn rớt mạng.
- Tắt tool / crash / lỗi → Windows tự gỡ hook, máy khách nhận lại quyền ngay.

## Dùng thế nào

1. Copy `MaintenanceCurtain.exe` sang máy khách (qua remote), chạy **Run as administrator**
   (cần quyền admin để hook input toàn hệ thống).
2. Chọn mẫu / sửa tiêu đề – phụ đề – logo – tiến độ.
3. Bấm **BẬT MÀN ĐEN**. Panel tự thu nhỏ, màn đen hiện phía khách, bạn làm việc như thường.
4. Xong việc: nhấn tổ hợp phím mở khóa (mặc định `Ctrl+Alt+Shift+F12` ×5).

## Cấu hình

- `config.ini` (cạnh file exe): cài đặt nhỏ, sửa tay được (tiêu đề, hotkey, số lần nhấn,
  thời gian an toàn...). Xem `config.sample.ini`.
- `curtain.log`: nhật ký bật/tắt.

## Build .exe

- **GitHub Actions** (khuyên dùng): push lên repo → workflow `Build EXE` tự tải AutoHotkey v2
  + Ahk2Exe và biên dịch, tải file ở tab **Actions → Artifacts**. Tạo tag `v*` để ra Release.
- **Thủ công**: cài [AutoHotkey v2](https://www.autohotkey.com/), chuột phải
  `MaintenanceCurtain.ahk` → *Compile Script* (Ahk2Exe).

## Giới hạn cần biết

- **Ctrl+Alt+Del** không thể chặn hoàn toàn từ user-mode (Windows bảo vệ sẵn). Tool chặn tối
  đa các phím còn lại; muốn chặn CAD thật sự phải can thiệp Group Policy / driver — v1 không làm.
- Màn đen "ẩn khỏi remote" cần Win 10 2004+. Máy cũ hơn: màn đen sẽ hiện cả phía bạn (lúc đó
  dùng hotkey tắt khi cần nhìn).
