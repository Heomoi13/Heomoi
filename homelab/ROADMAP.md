# Lộ trình cải thiện homelab — sau Giai đoạn 5 (GĐ8 → GĐ14)

Soạn 08/12/2026. Áp dụng các quy tắc chung của `README.md`, mục 2:
- 👤 là chủ nhà làm, 🤖 là Hermes làm;
- ⛔ là cổng chờ chủ nhà xác nhận bằng lời;
- lệnh sudo chỉ chạy qua `homelab-ops.sh` hoặc do chủ nhà tự chạy;
- không in bí mật.

**Repo này public**: không ghi mật khẩu, token, link ping hay vị trí camera vào file này.

## 0. Điểm xuất phát (khi xong GĐ5)

| Đã có | Còn thiếu |
|---|---|
| Dữ liệu gốc trên NAS RAID1, snapshot UGOS mỗi giờ (giữ 3 ngày) | **Mọi bản sao đều ở trong nhà** |
| restic: HDD 3TB trong server + Mac mini | Hai ổ WD Red **khoảng 6 năm tuổi, cùng lô** |
| UPS + NUT, tắt có thứ tự (chờ NAS tắt rồi mới tắt server) | **Chưa thử mất điện thật** (cổng 2b) |
| Healthchecks, Kuma, Beszel, Telegram, tự kiểm của Hermes | Chưa có tài liệu "dựng lại server từ đầu" |
| SSH chỉ dùng key, Dozzle có đăng nhập, khoá Immich quyền tối thiểu | Camera/IoT dùng chung mạng với server; UFW tắt |
| Claude Code chẩn đoán lỗi ở chế độ chỉ đọc (giai đoạn 1) | Container dùng `:latest`; Ubuntu chưa tự cài bản vá bảo mật |

## 1. Thứ tự đề xuất

Việc **miễn phí** làm trước, việc **tốn tiền** sau.

| GĐ | Nội dung | Chi phí | Thời gian chủ nhà | Khi nào |
|---|---|---|---|---|
| 8 | Thử mất điện thật (2b) + runbook dựng lại server | $0 | 15 phút + đọc runbook | Ngay sau GĐ5 |
| 9 | Cập nhật bảo mật tự động + khoá phiên bản container | $0 | ~30 phút | Tuần sau GĐ8 |
| 10 | Tách mạng IoT trên Deco + bật UFW | $0 | 1–2 giờ | Sau GĐ9 |
| 11 | Vận hành gọn: rà job Hermes, bộ nhớ, chẩn đoán giai đoạn 2, scrub Btrfs | $0 | ~1 giờ rải rác | Song song |
| 12 | Backup ngoài nhà (restic → Backblaze B2) | ~US$4–5/tháng | ~30 phút | Khi sẵn sàng chi |
| 13 | Thay 2 ổ WD Red (= GĐ3 và GĐ6 trong README) | ~A$400–500 cho 2 ổ | 2 buổi, cách nhau 2–3 tháng | Càng sớm càng tốt |
| 14 | (Tuỳ chọn) Cổng đăng nhập chung có HTTPS cho các dịch vụ web | $0 | 2–3 giờ | Khi rảnh |

Nếu một ổ WD Red **báo lỗi SMART** (ID 5/197/198 tăng) hoặc **RAID degraded**, thì **nhảy thẳng tới GĐ13**, bỏ qua thứ tự trên.

---

## GĐ8 — Chứng minh hệ thống tự phục hồi được

**Vì sao:** NAS tự tắt theo `ups0`, server chờ NAS tắt, và cả hai tự bật lại (phụ thuộc BIOS "After Power Loss") **chưa từng chạy thật**. Nếu không thử, lần mất điện thật đầu tiên chính là lần thử.

**8.1 👤 Cổng 2b**: kế hoạch chi tiết ở `GD8-1-THU-MAT-DIEN.md`. Thử theo đúng quy trình ở README GĐ2. Chọn buổi tối rảnh, báo trước cả nhà mất mạng khoảng 15 phút. Kết quả mong đợi theo dòng thời gian:

| Thời điểm | Sự kiện |
|---|---|
| Phút 0 | Telegram báo "⚡ Mất điện" |
| Phút 3 | Container dừng, gỡ NFS |
| Phút 5–6 | NAS tắt |
| Sau khi NAS tắt | Server tắt |
| Khoảng 1 phút sau | UPS cắt ổ cắm |
| Cắm điện lại | Khoảng 2 phút sau ổ cắm có điện, NAS và server tự lên |

🤖 Sau khi mọi thứ lên lại, kiểm tra:
- `cutover.sh status`, `docker ps` (đủ container);
- Immich, Home Assistant, camera;
- Healthchecks;
- log `homelab-ups-fsd.service`, ghi thời điểm từng bước vào EXECUTION-LOG.

Hỏng bước nào → sửa → thử lại. Server không tự lên → vào BIOS bật *After Power Loss = Power On*.

**8.2 🤖 Runbook "dựng lại server từ đầu"** (`homelab/RUNBOOK-DR.md`). Tình huống: SSD server chết, hoặc phải thay máy. Gồm:
- thứ tự cài lại: Ubuntu → Docker → Tailscale → NFS mount → `install.sh` → secrets → khôi phục restic → compose từng dịch vụ;
- **danh sách bí mật cần có và nơi chủ nhà cất chúng**: chỉ ghi tên, không ghi giá trị;
- dịch vụ nào khôi phục từ đâu (Postgres dump, HA backup, config trong `~/projects`);
- thời gian ước tính, và cách kiểm từng dịch vụ đã sống lại.

⛔ 👤 Đọc runbook và xác nhận mọi bí mật trong danh sách **đều có bản ở ngoài server** (Passwords, giấy).

**Xong khi:** 2b đạt, runbook có trong repo, danh sách bí mật đã đủ.

**Kết quả thử** (khôi phục từ ghi chép của Hermes trên server, bị mất khi gộp ROADMAP 31/12):
- **08/12, 16:40–16:52**: chạy pin 16:40:03 → sau 180 s dừng 24 container (61 s) → gỡ NFS → NAS tắt sau 100 s → FSD 16:45:52 →
  server tắt 16:46:07 (6 phút 04 s). BIOS đổi sang *Power On* → server tự bật 16:52:43. **Lệch:** 20 container `unless-stopped`
  không tự lên → thêm `homelab-ups-restore.service`.
- **31/12, 23:18–23:36**: tắt có thứ tự đạt, server tự bật 23:28:35. **Lệch:** server có mạng trước khi Deco sẵn sàng
  (`mount.nfs: Network is unreachable` 23:30:17) → mount NAS thất bại; `ups-restore` chờ 5 phút rồi vẫn bật 18 container
  (`immich_server` bị Docker từ chối vì thiếu thư mục nguồn; thư mục `/srv/nas` trên SSD chặn ghi nên 0 file lọt xuống).
  Sửa: `ups-restore.sh` tự thử mount lại tối đa 15 phút, không có NFS thì không bật container (commit d68f0ab). **Cần thử lại.**
- **01/01/2027**: theo yêu cầu chủ nhà, UPS giữ điện Deco + hộp quang **2 giờ** sau khi server tắt (`offdelay` 7200, `ondelay` 7320,
  UPS đọc lại đúng), kèm `homelab-ups-cancel.service` huỷ lệnh cắt khi server bật sớm (thử `upscmd shutdown.stop` → `OK`). Kiểm ở lần thử lại.

---

## GĐ9 — Cập nhật an toàn

**Vì sao:** khoảng 86 gói Ubuntu chưa cập nhật. Các container `:latest` có thể kéo bản lỗi, hoặc bản bị chèn mã, mỗi lần tạo lại.

**9.1 👤 Bản vá bảo mật Ubuntu tự động** (`unattended-upgrades`):
- chỉ nguồn `-security`;
- cài lúc 04:00;
- **không tự khởi động lại**. Khi cần khởi động lại, Hermes báo Telegram, chủ nhà chọn giờ.

🤖 Thêm vào tự kiểm tuần: số gói chờ cập nhật, và cờ `/var/run/reboot-required`.

**9.2 🤖 Khoá phiên bản container.** Liệt kê các container đang dùng `:latest` hoặc không ghi tag, rồi đổi sang **tag cụ thể hoặc digest** (giống cách đã làm với ha-fusion). Mỗi stack 1 commit, có kiểm tra sau khi tạo lại.

**9.3 🤖 Báo khi có bản mới** (Diun, hoặc script đọc registry):
- chỉ **báo** qua Telegram mỗi tuần, kèm link ghi chú phát hành;
- **không tự nâng cấp**;
- nâng cấp là việc chủ nhà duyệt từng lần;
- Immich nâng cấp riêng, đọc kỹ ghi chú phát hành vì hay có thay đổi phá vỡ tương thích.

**Xong khi:** `unattended-upgrades` chạy, 0 container dùng `:latest`, báo cáo bản mới đến mỗi tuần.

**Đã làm** (Hermes, 08/12; khôi phục từ ghi chép trên server):
- **9.1**: `apt full-upgrade` 98 gói + kernel 6.8.0-155, khởi động lại, đủ container, NUT `OL`, Tailscale online (exit node tắt).
  `unattended-upgrades` chỉ nguồn `-security` (+ESM), `Automatic-Reboot false`, timer 04:30 + trễ ngẫu nhiên 15 phút
  (`52homelab-unattended`), tự gỡ kernel cũ.
- **9.1b + 9.3**: tự kiểm 2 tuần/lần có khối "📦 Gói cập nhật"; `container_updates.py` (đọc manifest, nghỉ 2 s, lùi khi bị 429)
  chạy thứ Hai 09:00, chỉ báo.
- **9.2 đợt 1**: ghim digest 7 image (dozzle, beszel, beszel-agent, docker-socket-proxy, homepage, syncthing, calibre-web-automated;
  ha-fusion thêm tag). Kiểm `compose config -q` → `up -d --no-deps` → image ID không đổi → HTTP đạt.
  **Còn:** audiobookshelf, ollama, crawl4ai (chạy bằng `docker run`), `tools-api` (build từ `python:3.11-slim`), các image database.

---

## GĐ10 — Tách mạng IoT

**Vì sao:** camera, ổ cắm, bóng đèn, loa, Broadlink, hub Meross/Tapo dùng chung mạng với server và NAS. Thiết bị IoT ít được vá, nên một cái bị chiếm là vào thẳng được NAS và server. README mục 9.4 đang **hoãn UFW** chính vì lý do này.

**10.1 🤖 Kiểm kê, chỉ đọc.** Liệt kê thiết bị IoT (IP, MAC, hãng theo OUI tra **cục bộ**), và dịch vụ nào trên server **cần nói chuyện** với chúng: go2rtc ↔ camera (RTSP 554); HA ↔ Sonos, Tapo, Broadlink, Matter; HomeKit (mDNS).

**10.2 👤 Thử trên Deco.** Deco có **mạng IoT riêng** (IoT Network). Bước này rủi ro: HomeKit, AirPlay, Sonos, Matter **cần mDNS cùng mạng**, và Deco có thể chặn chiều IoT → mạng chính.

⛔ **Cổng 10a:** thử **một thiết bị** (ví dụ 1 camera) sang mạng IoT trước. Kiểm tra:
- go2rtc vẫn lấy được hình;
- HA vẫn điều khiển được;
- Apple Home vẫn thấy thiết bị.

Đạt thì chuyển dần từng nhóm. Không đạt thì quay lại và ghi nhận. Khi đó phương án là mua router hoặc switch hỗ trợ VLAN, ghi vào GĐ14.

**10.3 🤖 UFW trên server** (chỉ làm sau khi 10.2 đạt):
- mặc định chặn chiều vào;
- mở đúng các cổng trong README 9.3 cho mạng chính và Tailscale;
- **thêm luật `DOCKER-USER`**, vì cổng Docker publish đi vòng qua UFW;
- trước khi bật, giữ một phiên SSH mở, và đặt lệnh tự tắt UFW sau 5 phút (`at`) phòng khi tự khoá mình ra ngoài.

**10.4 Quy tắc Tailscale** (rút ra từ sự cố 12/2026: Pi `vn-relay` ở Việt Nam quảng bá `192.168.0.0/24`, trùng dải LAN nhà. Mac mini bật "Use Tailscale subnets" nên đẩy cả kết nối trong nhà sang Việt Nam, làm hỏng AirPlay; backup-mac may còn đi LAN):
- 👤 **Không duyệt subnet route trùng dải LAN nhà** (LAN nhà là **một mạng `192.168.0.0/22`**, tức `192.168.0.x`–`192.168.3.x`: Deco, server `.0.88`, NAS `.1.123` đều chung mạng này). Máy ở xa muốn quảng bá LAN của nó thì dùng dải khác hẳn.
- 👤 Máy **luôn ở trong nhà** (Mac mini, server): tắt **accept-routes / Use Tailscale subnets**.
- 👤 Nhãn **Exit Node ⚠** của homeserver (đang xin làm exit node, chưa duyệt): không cần thì tắt advertise trên server (`tailscale set --advertise-exit-node=false`), cần thì duyệt.
- 👤 Mac mini có 2 card mạng cùng dải (Ethernet `.77`, Wi-Fi): tắt Wi-Fi, hoặc xếp Ethernet lên đầu trong Network → Set Service Order.
- 🤖 Thêm vào job rà định kỳ: `tailscale status --json` → báo Telegram nếu có `PrimaryRoutes` nào chồng lên `192.168.0.0/22` (chỉ đọc).
- 👤 **Đặt DHCP reservation trên Deco** (sau lần dời modem 23/12, 18 thiết bị đổi IP): bắt buộc cho server, NAS, Mac mini, camera (go2rtc gọi RTSP theo IP), Broadlink, Tapo, Apple TV (hub HomeKit), Sonos. Gom IoT vào một khoảng IP riêng để 10.2 tách mạng dễ hơn. 🤖 Hermes soạn bảng MAC → IP đề xuất, chỉ đọc.

🤖 Cập nhật README 9.1, 9.3 và 9.4.

**Xong khi:** IoT ở mạng riêng, mọi tính năng nhà thông minh vẫn chạy, UFW bật và có luật `DOCKER-USER`, rà cổng lại khớp bảng.

---

## GĐ11 — Vận hành gọn

| Việc | Ai | Nội dung |
|---|---|---|
| 11.1 Rà job Hermes (khoảng 40 cron) | 🤖 đề xuất, 👤 duyệt | Bảng: job, mục đích, lần chạy gần nhất, có còn cần không. Tắt job thừa (không xoá ngay, để 2 tuần rồi mới xoá) |
| 11.2 Bộ nhớ Hermes | 🤖 | Bộ nhớ chỉ giữ **quy tắc**. Ghi chú dài hạn chuyển sang skill hoặc file trong `~/.hermes/notes/` (600), bộ nhớ chỉ giữ dòng trỏ tới đó |
| 11.3 Chẩn đoán giai đoạn 2 | ✅ quyết 01/01/2027: **không bật** | Chỉ bật tự động nếu 2 tuần thủ công cho kết quả đúng và không có khẳng định nào thiếu bằng chứng. Đánh giá 01/01: chỉ 4 lần (07–08/12), 1 đúng, 3/4 có khẳng định sai lấy từ bộ nhớ cũ ("HA đã xoá"), bộ thu log cắt thiếu. Giữ `ops_diag.py` để gọi tay. Xét lại chỉ khi đã sửa bộ thu log + chặn khẳng định không có bằng chứng và có ≥ 8 lần chạy tay đúng |
| 11.4 Scrub Btrfs bằng tay | 🤖 viết hướng dẫn, 👤 chạy | UGOS không tự scrub pool RAID1. **3 tháng một lần** chạy scrub (qua UGOS nếu có nút, hoặc SSH vào NAS), ghi kết quả. Hermes đặt lời nhắc |
| 11.5 Sức khoẻ SSD server | 🤖 | Thêm vào tự kiểm tuần: % mòn (`smartctl` qua `homelab-ops.sh`), dung lượng còn trống. SSD đang giữ Postgres và HA |
| 11.6 Dự báo dung lượng | 🤖 | Mỗi tháng: dung lượng NAS, HDD backup và Mac tăng bao nhiêu, ước còn bao lâu thì đầy |
| 11.8 Thu hẹp quyền Docker của Hermes | 🤖 đề xuất, ⛔ 👤 duyệt | `namdo` trong nhóm `docker` = root (21/12: Hermes dùng `docker run -v /etc/...` đọc file root). Phương án: Hermes đi qua docker-socket-proxy chỉ cho phép list/inspect/logs/start/stop/restart, không `create`, không bind-mount; thao tác khác qua verb `homelab-ops.sh`. Trước mắt: quy tắc cấm trong memory |
| 11.7 Việc treo | 👤 / 🤖 | Che token cũ trong `state.db` (quy trình đã duyệt); khoá Composio (chủ nhà quyết); tải lại 27 Live Photo đã cứu vào Immich |

---

## GĐ12 — Backup ngoài nhà (offsite)

**Vì sao:** cháy, trộm, ngập, hoặc ransomware lan qua mạng sẽ làm mất **cả** NAS, HDD lẫn Mac. Quy tắc 3-2-1: 3 bản, 2 loại thiết bị, **1 bản ngoài nhà**.

**Phương án:** thêm đích thứ ba cho restic là **Backblaze B2**:
- **mã hoá trước khi gửi**, B2 không đọc được dữ liệu;
- **chỉ phần quan trọng**: ảnh gốc Immich, `share`, dump DB, cấu hình. Không gửi video mã hoá lại, thumbnail, `timemachine`;
- khoảng 620 GB × US$6/TB/tháng ≈ **US$4–5/tháng**. Tải về khi cần khôi phục có thể tốn thêm phí.

**12.1 👤** Tạo tài khoản B2, tạo bucket **riêng tư**, bật **Object Lock** để chống ransomware xoá backup. Tạo application key **chỉ cho bucket đó**. Cất key vào `/etc/homelab/secrets.env` bằng `read -s`.

**12.2 🤖** Thêm `restic-backup.sh offsite`:
- timer hằng tuần, hoặc hằng đêm nếu băng thông cho phép;
- giới hạn tốc độ tải lên để không làm nghẽn mạng nhà;
- có check Healthchecks riêng.

⛔ **12.3** Lần tải đầu (620 GB) mất vài ngày với tốc độ upload 50 Mbps. Chạy vào ban đêm, bạn duyệt lịch chạy.

**12.4 🤖 Diễn tập khôi phục** từ B2: lấy lại một album nhỏ, so checksum.

**Phương án rẻ hơn** (miễn phí, nhưng thủ công): một ổ USB cất ở nơi khác (công ty, nhà người thân), mỗi tháng mang về cập nhật một lần.

---

## GĐ13 — Thay 2 ổ WD Red

Làm theo **GĐ3 và GĐ6 đã có sẵn trong README**: thay **từng ổ một**, rebuild xong và kiểm tra rồi mới làm ổ thứ hai, cách nhau 2–3 tháng. Mua 2 ổ **khác lô** (hoặc khác hãng cùng dung lượng). Ổ NAS: WD Red Plus hoặc Seagate IronWolf, **CMR**, ≥ 4TB.

Trước mỗi lần thay:
- **11.4b đã đạt**: scrub Btrfs từng ổ riêng đều 0 lỗi (vì `md check` 02/01 thấy ~2,25 TiB lệch giữa 2 ổ; rebuild chép toàn bộ từ ổ ở lại, nên phải chắc ổ ở lại có bản tốt);
- backup restic trên **cả 3 đích** đều mới trong vòng 24 giờ;
- cổng 2b đã đạt, vì rebuild 7–8 giờ cần UPS đáng tin.

---

## GĐ14 — (Tuỳ chọn) Cổng đăng nhập chung có HTTPS

**Vì sao:** các rủi ro đang chấp nhận trong README 9.4 gồm Homepage không đăng nhập, calibre-web mật khẩu mặc định, dashboard tài chính dùng basic auth qua HTTP.

**Phương án:** Caddy (reverse proxy, chứng chỉ HTTPS qua Tailscale hoặc DNS nội bộ) + Authelia (một lần đăng nhập, có 2FA) đứng trước các dịch vụ web. Mỗi dịch vụ chuyển sang chỉ nghe ở 127.0.0.1, đi qua Caddy.

**Đổi lại:** thêm 2 thành phần phải bảo trì, và nếu Caddy chết thì mất truy cập mọi dịch vụ. Chỉ nên làm khi GĐ8–GĐ13 đã xong.

---

## Theo dõi tiến độ

Hermes cập nhật bảng dưới đây sau mỗi việc, kèm commit và ngày. Không đánh dấu xong khi chưa có bằng chứng (log, kết quả kiểm).

| GĐ | Trạng thái | Ngày | Ghi chú |
|---|---|---|---|
| 8 | 🟡 đang làm | 31/12/2026 | 8.2 runbook ✅ (bí mật 1–6 có bản ngoài server). 8.1 thử 08/12 và 31/12, cả 2 lần lệch ở bước bật lại container → đã sửa. **Lần 3 (02/01/2027 00:10)**: tắt có thứ tự ✅, Wi-Fi còn suốt ✅, huỷ lệnh cắt 🔁 ✅, bật lại đủ 19 container ✅; **NAS không tự tắt** ❌ (upsd chỉ nghe 127.0.0.1 sau reboot 01/01) → đã sửa (drop-in nut-server + cảnh báo monitor), UGOS 1.22 điền Identifier `ups0`. **Lần 4 (02/01 ~12:10)**: NAS tự tắt ở phút 5, không có tin "NAS chưa tắt", server tắt sau NAS, 🔁 huỷ lệnh cắt (còn 7020 s), bật lại đủ 19 container ✅. Kiểm sau (Hermes 12:23, EXECUTION-LOG b49b535) 6/6 ✅: rút điện 12:07, FSD 12:10:17, dừng container 60 s, NAS tắt hẳn 12:14:10 (160 s trong bước chờ), ups-restore 19/19 lúc 12:18:21, RAID/SMART không bất thường. Chỉ còn chờ: backup đêm 02→03/01 đạt + ổ Backup Mac được tháo → GĐ8 xong |
| 9 | ✅ xong | 01/01/2027 | 9.1, 9.1b, 9.3 xong. 9.2: mọi container đang chạy ghim `tag@digest`; ollama, knowledge_db, noikinh_db sang compose; `noikinh_db` vào `DB_DUMPS`. 23 gói ngoài `-security` cài tay 01/01 (Docker, kernel 6.8.0-163, Tailscale), khởi động lại: 18 container, Immich healthy, 0 service lỗi. Ngoại lệ: `finance-dashboard`, `ima2-redis` (dừng, xoá sau 15/01), `ollama` restart no (chờ quyết) |
| 10 | 🟡 đang làm | 02/01/2027 | **10.1 kiểm kê xong**: 41 thiết bị (hạ tầng 8, Apple 2, camera 9, IoT 13, loa/TV 8, khách/công ty 1); so 11/2026: 17 đổi IP, DHCP còn cấp lại IP liên tục. go2rtc 7/7 luồng OK; HA 41 entity `unavailable`, phần lớn do đổi IP → việc đầu của dự án HA (sửa host). **10.4**: DHCP reservation theo **IP hiện tại** (không gom dải, tránh trùng IP cũ), 39/42 dòng đã nhập Deco (3 Deco không đặt được: chính là gateway, 2 vệ tinh do mesh quản); ping 39/39 OK, đèn L510E khớp MAC. Tailscale: không route chồng LAN; Mac "Logisticss-Mini" còn bật accept-routes (👤 tắt). Bảng IP/MAC chỉ trong notes Hermes (600). Thứ tự đã chọn: **HA trước**, 10.2–10.3 (tách mạng + UFW) sau khi HA ổn. Còn: Hermes kiểm lại reservation + Kuma 03/01 |
| 11 | 🟡 đang làm | 01/01/2027 | 11.1 rà job: 46 → 45 job (2 xoá, 3 pause, 1 gộp); `container_updates` lấy image từ container đang chạy; `hc_knowledge_backup` dời 01:45. Bộ lọc "Calendar từ Email" áp dụng (29 → ~4 tin/28 ngày). `smart_alert_watch.py` thêm SMART -H + nhiệt CPU, nhận ổ theo model (trước đó HDD đổi tên `/dev/sdc`→`sdb` sau khởi động lại nên bị bỏ sót); chạy song song `hw_health_check.sh` tới 08/01. Homeserver Monitor có `expected-stopped.txt` (container dừng có phép, có hạn). `ollama` giữ `restart: no` (pipeline KB dừng từ 07/12). 11.2 xong: MEMORY 77,5% → 65,4%, USER 91,6% → 79,8%; mọi quy tắc giữ nguyên văn, thêm cấm `--no-verify`, không đụng container khi bảo trì, dòng ưu tiên "an toàn thắng tự quyết"; checklist 12/12. CWA giữ MK admin mặc định (chủ nhà quyết 01/01; chỉ LAN, không mở Internet) → GĐ10 chặn cổng CWA khỏi mạng IoT. 11.7 `~/backup-tmp` (66 GB): kiểm bằng root, ebooks 7.406 giống hệt NAS, 32 file khác đều NAS mới hơn; 99 file chỉ có ở backup-tmp đã chép vào `Data/archive/backup-tmp-2027-01-01/` (sha256 khớp; không chép `state.db` cũ và `docker-inspect.json` cũ vì có bí mật chưa che); thư mục chuyển vào `~/.cache/backup-tmp.xoa-sau-20270115` (restic loại trừ), xoá sau 15/01. 11.8 đợt 1 (01/01): `hermes-dockerproxy` chỉ đọc (POST=0; kiểm mã nguồn: POST=1 mở cả tạo container, EXEC cần POST=1) dựng xong; job phát hiện `docker events` 15′; `homelab-ops.sh container start|stop|restart` có danh sách `OPS_CONTAINERS`. Sự cố: Hermes tạo container `--privileged`/bind `/etc` để thử (chỉ create, không chạy, không đụng host) → thêm quy tắc cấm vào bộ nhớ. Đợt 2 (02/01): verb `container` cài + test (chặn DB, `rm`, tên lạ); `immich_postgres` mở `127.0.0.1:5435`; 3 role chỉ đọc (`immich_ro` 4 bảng, `knowledge_ro`, `noikinh_ro`), mật khẩu trong `~/.config/hermes-db-ro.env` (600); 6/7 script bỏ `exec`, kết quả giống bản cũ; Immich DB thêm `REVOKE CREATE ON SCHEMA public FROM PUBLIC` (PG14 mặc định cho mọi role tạo bảng; Immich dùng superuser nên không ảnh hưởng — nếu sau này Immich đổi sang user thường thì xem lại). Đợt 3 (02/01 12:47–12:55): `mount_guard` bỏ `exec` (đọc Mounts qua `inspect` + `findmnt` trên host); drop-in `DOCKER_HOST=tcp://127.0.0.1:2376` **chỉ cho `hermes-gateway`**; 10 bài kiểm đạt (đọc được ps/inspect/logs/events; pull/volume create/restart → 403, không có gì mới; verb `container restart` chạy; script giám sát như cũ; shell `namdo` không bị `DOCKER_HOST`). Quy tắc memory: cấm vượt proxy. Sửa thêm đo ffmpeg (`docker top` mặc định). Chạy song song tới 09/01, job `docker_403_audit` báo 403 lạ. Còn: khoảng 10/01 👤 `sudo gpasswd -d namdo docker` nếu không có 403 lạ. 11.5 + 11.6 xong: SSD BX500 1TB còn 100% tuổi thọ, đã ghi 2,29 TB (0,6% TBW 360 TB), ~12 GB/ngày; `monitor.sh` canh thêm dung lượng SSD; Hermes ghi mẫu dung lượng mỗi ngày 07:05 (im lặng, chỉ báo khi SSD < 50%, ghi > 50 GB/ngày 3 ngày liền, hoặc dự báo tới 80% < 6 tháng), báo cáo tháng ngày 2 lúc 09:30 (có dự báo từ 02/02/2027). 11.7 (02/01): `state.db` Hermes có 5 token cũ (3 bot Telegram, 2 Anthropic `setup-token`) → **đã che** (`mask_state_db.sh`, 116 bản ghi gồm cột reasoning + 2 bảng FTS → 0; lần 1 lỗi giao dịch, tự khôi phục từ `.bak`, sửa và thử trọn trên bản copy rồi chạy lại). Chủ nhà **quyết giữ nguyên token** (không xoay; token Anthropic hết hạn ~10/2027; bản backup restic cũ vẫn chứa). Tắt `hermes-gateway-orchestrator` (3,3 tháng không dùng). 27 Live Photo: đã có đủ trong Immich. Còn: Composio (chủ nhà quyết), so 225 file `_rescued` trên ổ Backup Mac. 11.4: UGOS không có scrub → chạy `sudo btrfs scrub start -c 3 /volume1` qua SSH. Lần đầu 01/01/2027: 978 GiB, 1 giờ 56, **không lỗi**. Lần sau ~01/04/2027. `md check` 02/01 (13:15–22:45, ~9,5 giờ): [UU], không lỗi đọc, nhưng **`mismatch_cnt` = 4.824.046.208 sector (~2,25 TiB)**. Giả thuyết: RAID tạo không đồng bộ ban đầu, phần lệch nằm ở **vùng chưa từng ghi** (dữ liệu chỉ ~1 TiB; scrub 01/01 0 lỗi). **Chưa chạy `repair`** (md không biết bản nào đúng). Còn: **11.4b** scrub Btrfs từng ổ (write-mostly lần lượt `sdb2` rồi `sda2`) → cả hai 0 lỗi thì mới `repair`; là điều kiện trước GĐ13 |
| 12 | chưa bắt đầu | | |
| 13 | chưa bắt đầu | | |
| 14 | chưa bắt đầu | | |
