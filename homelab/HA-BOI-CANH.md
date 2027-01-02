# Bối cảnh cho dự án Home Assistant

> Dành cho một cuộc trò chuyện mới về phát triển Home Assistant (HA): đọc file này trước.
> Hạ tầng chung (backup, UPS, mạng, tường lửa, Docker) thuộc dự án homelab. Xem [ROADMAP.md](ROADMAP.md).
> Cập nhật: 02/01/2027.

## 1. Tài liệu liên quan

| File | Nội dung |
|---|---|
| [home-devices/README.md](home-devices/README.md) | Thiết kế gốc: kiến trúc đích, giai đoạn D (HA + HomeKit Bridge), danh sách tích hợp D2.1–D2.9, bài kiểm D4, ý tưởng tự động hoá D5, backup D6 |
| [home-devices/OUTCOMES-AND-ROADMAP.md](home-devices/OUTCOMES-AND-ROADMAP.md) | Mục tiêu, rủi ro, vòng đời thiết bị, định hướng mua sắm (ưu tiên Matter hoặc API cục bộ) |
| [home-devices/compose/docker-compose.yml](home-devices/compose/docker-compose.yml) | Mẫu compose HA + Matter server (`network_mode: host`) |
| [ROADMAP.md](ROADMAP.md) | GĐ10 tách mạng IoT (ảnh hưởng trực tiếp tới HA), GĐ11.8 quyền Docker của Hermes |
| [RUNBOOK-DR.md](RUNBOOK-DR.md) | Dựng lại server, khôi phục từ backup |

## 2. Hiện trạng đã xác nhận (01–02/01/2027)

- **HA** `ghcr.io/home-assistant/home-assistant:2026.11.2` và **Matter server** `python-matter-server:8.1.0`: chạy Docker trên homeserver, compose project `home-devices`, ghim `tag@digest`, cả hai `healthy`.
- **Camera**: go2rtc `1.9.14` (ghim) restream cục bộ. go2rtc là **nơi duy nhất** giữ mật khẩu camera; HA đọc camera qua go2rtc.
- **Dashboard phụ**: container `ha-fusion`.
- **Hermes** gọi HA API bằng token của user **không phải admin**, qua script `ha_api.py` (chỉ GET).
- **Backup**: restic backup toàn bộ `/home/namdo` hằng đêm (gồm thư mục config HA). File SQLite đang chạy có thể không nhất quán trong bản backup, nên vẫn cần **backup của chính HA** (mục D6).
- **SSD server**: bộ ghi lịch sử (recorder) của HA là nguồn ghi lớn nhất, khoảng 1,2 GB/ngày. Hiện chưa đáng lo (SSD mới dùng 0,6% TBW), nhưng nên để ý khi thêm nhiều cảm biến.
- **Thiết bị trong nhà** (kiểm kê 11/2026, chung): khoảng 9 camera Tapo + hub H500; khoảng 23 IoT (Tapo, Meross, BroadLink, Tuya, ESP32); loa và TV (Sonos, HomePod mini, Apple TV, Google Home, TV Hisense). Apple TV và HomePod mini làm home hub và Thread border router.
- Mất điện: UPS tắt HA có thứ tự, rồi tự bật lại sau khi có điện (GĐ8).

## 3. Chưa xác nhận: kiểm trước khi làm

Bước đầu tiên của dự án là Hermes **kiểm kê chỉ đọc** các điểm sau:

- Đường dẫn config thật (`docker inspect homeassistant`, phần Mounts). Thiết kế cũ ghi `~/homeassistant/config`.
- Danh sách integration đang có, số entity theo domain, số automation/script/scene.
- HomeKit Bridge đã ghép đôi với Apple Home chưa; bridge nào, mode nào.
- HA đã bật **Backup tự động** chưa (D6), giữ mấy bản, nằm ở đâu.
- Lỗi và cảnh báo trong log HA 7 ngày qua (gom theo integration).
- Cấu hình recorder (giữ bao nhiêu ngày, loại trừ entity nào).
- Các mục D2.x nào đã làm, mục nào chưa.

**Đã biết từ kiểm kê GĐ10.1 (02/01/2027)** (bảng chi tiết chỉ nằm trong notes của Hermes, quyền 600):
- 213 entity, 41 `unavailable`. Nguyên nhân chính: **thiết bị đổi IP** mà HA vẫn gọi IP cũ (1 đèn Tapo, 2 loa SYMFONISK), cộng 1 ổ cắm dùng theo mùa đang rút điện và 1 thiết bị `dining_room_2` chưa rõ.
- Đã đặt DHCP reservation theo **IP hiện tại** (GĐ10.4). **Việc đầu tiên của dự án HA:** sửa host của các tích hợp còn trỏ IP cũ (Reconfigure), rồi kiểm lại số entity `unavailable`.
- go2rtc: 7 luồng camera đều lấy được hình. Trên LAN có 9 camera, nên cần xem 2 camera còn lại có cần đưa vào go2rtc/HA không.

## 4. Quy tắc bắt buộc

1. **Không đọc hay in bí mật**: `.storage/`, `secrets.yaml`, `*.env`, `go2rtc.yaml`, token. Chỉ được nói tên file và số dòng.
2. **HA API chỉ GET.** Không gọi service HA (bật/tắt thiết bị, chạy automation…) khi chủ nhà chưa giao từng việc.
3. **HA database chỉ đọc**, và chỉ cột `entity_id` + `state`.
4. **Chưa duyệt thì không áp dụng.** Sửa file: `.bak` trước, gửi diff, kiểm cấu hình trước khi reload/restart. HA chạy Docker nên không có lệnh `ha`. Kiểm bằng giao diện (Developer Tools → YAML → Check configuration), hoặc chủ nhà chạy `docker exec homeassistant python -m homeassistant --script check_config -c /config`. Hermes sắp mất quyền `docker exec` (GĐ11.8).
5. **Restart HA phải xin phép.** Hermes dùng `sudo /opt/homelab/bin/homelab-ops.sh container restart homeassistant`.
6. **Tài khoản cloud của hãng** (Tapo, Meross, Tuya…) và **tài khoản owner HA** do chủ nhà tự nhập hoặc tạo. Hermes không nhận, không lưu, không đọc lại.
7. **Mỗi lần chỉ thêm một integration**, kiểm xong (D2: hiện trong HA, điều khiển được, trạng thái cập nhật < 5 giây, restart vẫn còn) mới sang cái tiếp theo.
8. **Không đổi IP thiết bị đang chạy.** Chỉ đặt DHCP reservation cho IP hiện tại.
9. **Repo công khai**: không đưa sơ đồ nhà, vị trí camera, bảng IP/MAC, tên người, lịch sinh hoạt. Danh sách chi tiết để trong notes của Hermes (quyền 600).
10. **Không làm 02:00–05:30** (giờ backup). Không làm khi có `/run/homelab-maintenance`.
11. **Tự động hoá liên quan camera, khoá cửa, báo động, hay gửi ảnh ra ngoài** là quyết định riêng tư của gia đình: chủ nhà quyết từng cái.

## 5. Nâng cấp HA

- Tối đa 1 lần/tháng. Đọc phần **Breaking changes** của các bản từ bản đang chạy tới bản mới.
- Trước khi nâng: backup của HA + ghi lại digest đang chạy.
- Nâng: đổi `tag@digest` trong compose, `docker compose up -d`, kiểm log và các bài D4.
- Hoàn tác: quay về digest cũ, khôi phục backup HA nếu config đã bị migrate.
- Báo cáo `container_updates` (thứ Hai) sẽ báo khi có digest mới. Không tự nâng.

## 6. Ranh giới với dự án hạ tầng

Những việc sau **không làm trong dự án HA**. Ghi vào ROADMAP hoặc hỏi ở dự án homelab:

- Tách mạng IoT, luật tường lửa UFW, mở cổng (GĐ10).
- Đổi quyền Docker, thêm container mới ngoài compose `home-devices`.
- Đổi backup, thêm thư mục vào restic.
- Thêm phần cứng (dongle Zigbee/Thread, thiết bị HA riêng): cần tính UPS, USB passthrough, backup.

## 7. Ý tưởng đã có (chưa làm)

- Tự động hoá khởi đầu (D5): camera ngoài trời phát hiện người sau 22:00 → bật đèn + báo; cả nhà vắng → tắt ổ cắm không cần; nút "Đi ngủ".
- Ghi hình camera (Frigate → NAS): tuỳ chọn, cần quyết định riêng tư; server hiện yếu cho Frigate.
- Định hướng 2027–28: tách HA sang thiết bị riêng (mini PC hoặc HA Green) để bớt phụ thuộc homeserver.
- Thay thiết bị cloud-only dần bằng Matter hoặc thiết bị có API cục bộ khi hỏng.
