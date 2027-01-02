# Kế hoạch nâng cấp homelab — chỉ dẫn thực hiện cho Hermes

> Tài liệu này là **kịch bản thực hiện** cho Hermes Agent (chạy trên homeserver) và cho chủ nhà.
> Mọi lệnh đều chạy trên **homeserver** (192.168.0.88) bằng `sudo`, trừ khi ghi rõ.

## 1. Mục tiêu và phạm vi

**Vấn đề hiện tại** (theo sơ đồ homelab 21/11/2026):

| Rủi ro | Hậu quả |
|---|---|
| Dữ liệu gốc (26k ảnh, 10k video, sách, Data) nằm trên **1 ổ HDD desktop** Seagate ST3000DM003 | Hỏng ổ là mất bản gốc |
| Backup lên NAS **chưa bật** | Thực tế chỉ có 2 bản |
| rsync sang Mac M2 chỉ giữ lịch sử 90 ngày (`--backup-dir _history`), không kiểm tra toàn vẹn | Hỏng âm thầm phát hiện muộn hơn 90 ngày là mất; không biết bản backup còn đọc được không |
| Ảnh gốc Immich (~90 GB) nằm trên **SSD hệ thống đơn** (Crucial BX500) | Hỏng SSD là mất ảnh tải lên từ điện thoại |
| Không có UPS | Mất điện đột ngột có thể hỏng RAID / Btrfs |
| 2 ổ WD Red trong NAS ~6 năm, cùng đợt | Dễ hỏng gần nhau, nhất là lúc rebuild |

**Đích đến:**

```
   NAS UGREEN (DỮ LIỆU GỐC)  RAID1 + Btrfs + snapshot
          │ NFS, mount tại /srv/nas (giữ nguyên đường dẫn → container không phải sửa)
          ▼
   Homeserver ── Immich (Postgres + thumbnail + video encode trên SSD)
                 Syncthing (~/LLM_Vault), Calibre (~/cwa) — dữ liệu nhỏ, ở lại SSD, backup restic
          │ restic (có lịch sử phiên bản)
          ├──▶ HDD 3TB trong server  /srv/backup   hằng đêm 02:30   (bản 2)
          └──▶ Mac M2 /Volumes/Backup              hằng đêm 04:00   (bản 3)
```

**Ngoài phạm vi (chủ nhà đã quyết định):** không nâng card mạng 2,5G; chưa làm backup ngoài nhà (offsite).

**Điều chỉnh sau khảo sát (cổng 0, 21/11/2026):**
- Server **không có SSD**: ổ hệ thống là SSD SATA Crucial BX500. Mọi chỗ ghi "SSD" là ổ này; `/srv/fast` là thư mục trên nó.
- Ảnh gốc Immich tải lên nằm ở `~/immich/library` trên SSD, không phải `/srv/nas` → thêm **bước 4.0** đưa nó vào `/srv/nas` trước cutover.
  Video transcode (`/srv/nas/share/immich-encoded`, 145 GB) và thư viện ngoài (`/srv/nas/share/photos`, 490 GB) đã ở `/srv/nas`.
- Share `[timemachine]` (`/srv/nas/timemachine`) chưa từng dùng (16 KB).
- Syncthing và Calibre **không dùng `/srv/nas`** (dữ liệu ở `~/LLM_Vault`, `~/cwa`). Chúng ở lại SSD và được restic backup hằng đêm.
  Calibre dùng SQLite nên ở SSD là đúng.
- Không có Home Assistant trên server.
- Samba (`[share]`, `[timemachine]`) và cron finance đọc `/srv/nas` → cutover tự dừng `smbd` và `cron` rồi chạy lại.
- Ổ backup trên Mac là ổ USB APFS chỉ mount khi backup → script tự `diskutil mount/unmount` qua SSH.
- **UGOS không cho SSH bằng khoá:** user không có thư mục home, `/home` chỉ đọc, giao diện không có tuỳ chọn bật home
  (đã kiểm User Management và File Service, 22/11/2026). Vì vậy:
  - Giám sát RAID/SMART của NAS dùng **thông báo có sẵn của UGOS** (app UGREEN NAS / email), **không bật** `homelab-nas-health.timer`.
  - Server vẫn tự giám sát phía mình: `homelab-monitor-storage` (mount `/srv/nas`) và Healthchecks của các job backup.
  - GĐ2: không tắt NAS qua SSH nữa — NAS là NUT secondary của server, nhận lệnh FSD (đã viết lại GĐ2, 26/11/2026).
  - GĐ3/6: `nas-precheck.sh` không đọc được `/proc/mdstat` của NAS → kiểm tra RAID và SMART trên giao diện UGOS (Storage Manager).

## 2. Quy tắc bắt buộc cho Hermes

1. **Làm tuần tự từng giai đoạn.** Không nhảy cóc, không gộp giai đoạn.
2. **⛔ = CỔNG DỪNG.** Đến đó phải dừng, gửi báo cáo cho chủ nhà, và **chỉ tiếp tục khi có xác nhận rõ ràng**.
3. **👤 = việc của người** (thao tác trên giao diện UGOS, cắm dây, mua đồ). Hermes chỉ hướng dẫn và kiểm tra kết quả.
4. **Không bao giờ** in, gửi hay commit giá trị bí mật: token Telegram, URL Healthchecks, mật khẩu restic/NUT/DB.
5. **Không bao giờ** chạy `rm -rf`, `mkfs`, `wipefs`, `dd of=/dev/...` ngoài đúng bước được ghi trong tài liệu này.
6. Khi một script báo **KHÔNG ĐẠT** hoặc lỗi: **dừng lại và báo cáo**, không tự sáng tạo cách khác.
7. Không chạy các bước dừng dịch vụ (cutover, thay ổ) trong khung **01:30–05:30** (lịch backup) trừ khi chủ nhà yêu cầu.
8. Sau mỗi giai đoạn, ghi một báo cáo ngắn: đã làm gì, kết quả kiểm tra, bất thường. Log nằm ở `/var/log/homelab/`.
9. **Quyền root của Hermes chỉ qua một cổng:** `sudo /opt/homelab/bin/homelab-ops.sh <lệnh>`. Script này do root sở hữu,
   chỉ có lệnh kiểm tra và bật timer có tên cố định. Không lưu mật khẩu sudo trong file, không xin `NOPASSWD`
   cho `rsync`, `systemctl`, `bash`, `cp`, trình soạn thảo hay script nằm trong thư mục mà `namdo` sửa được
   (mỗi thứ đó đều tương đương toàn quyền root). Lệnh thay đổi lớn (`cutover.sh switch/rollback`,
   `prepare-backup-disk.sh`, `restic-init.sh`, `install.sh`, sửa `/etc`) → Hermes soạn sẵn lệnh, **chủ nhà tự chạy**.

   Chủ nhà cấp một lần:

   ```bash
   echo 'namdo ALL=(root) NOPASSWD: /opt/homelab/bin/homelab-ops.sh' | sudo tee /etc/sudoers.d/homelab-hermes
   sudo chmod 440 /etc/sudoers.d/homelab-hermes && sudo visudo -c
   ```

## 3. Cấu trúc thư mục

```
homelab/
├── README.md                     ← tài liệu này
├── install.sh                    ← cài script/unit, không bật gì
├── bin/
│   ├── lib.sh                    ← hàm dùng chung (log, Telegram, Healthchecks, khoá)
│   ├── 00-discover.sh            ← GĐ0: khảo sát, chỉ đọc
│   ├── setup-nfs.sh              ← GĐ1: kiểm tra và tạo automount NFS
│   ├── seed-to-nas.sh            ← GĐ1: sao lưu mồi hằng tuần lên NAS
│   ├── db-dump.sh                ← dump các Postgres (Immich, knowledge_db) trước mỗi lần backup
│   ├── nut-shutdown.sh           ← GĐ2: tắt máy có thứ tự khi UPS yếu pin
│   ├── nut-notify.sh             ← GĐ2: báo sự kiện UPS lên Telegram
│   ├── nas-precheck.sh           ← GĐ3/6: kiểm tra trước/sau thay ổ NAS
│   ├── cutover.sh                ← GĐ4: chuyển dữ liệu gốc sang NAS (+ rollback)
│   ├── prepare-backup-disk.sh    ← GĐ5: format HDD cũ thành ổ backup
│   ├── restic-init.sh / restic-backup.sh / restic-maintain.sh  ← GĐ5
│   ├── monitor.sh                ← GĐ5: giám sát mount, dung lượng, RAID, SMART NAS
│   └── restore-drill.sh          ← GĐ7: diễn tập khôi phục
├── config/                       ← mẫu cấu hình (→ /etc/homelab/)
├── systemd/                      ← service + timer (→ /etc/systemd/system/)
├── nut/                          ← cấu hình UPS (→ /etc/nut/)
└── compose/immich/               ← mẫu override thumbnail lên SSD
```

## 4. Tổng quan tiến độ

| GĐ | Nội dung | Ai | Thời điểm | Dừng dịch vụ? |
|---|---|---|---|---|
| 0 | Khảo sát hiện trạng | 🤖 | Ngay | Không |
| 1 | Bật NFS + sao lưu mồi lên NAS | 👤 + 🤖 | Tuần 1 | Không |
| 2 | UPS + NUT | 👤 + 🤖 | Tuần 1–2 | Không |
| 3 | Thay ổ WD Red **thứ nhất** | 👤 + 🤖 | Tuần 2 (trước GĐ4) | Không |
| 4.0 | Đưa ảnh gốc Immich từ SSD vào `/srv/nas` | 🤖 (⛔) | Tuần 3, trước cutover | Immich ~30 phút |
| 4 | Cutover: dữ liệu gốc lên NAS | 🤖 (⛔) | Tuần 3, buổi tối | Immich, Samba, cron ~1–3 giờ |
| 5 | restic + snapshot + giám sát | 👤 + 🤖 | Sau GĐ4 ≥ 14 ngày | Không |
| 6 | Thay ổ WD Red **thứ hai** | 👤 + 🤖 | 2–3 tháng sau GĐ3 | Không |
| 7 | Diễn tập khôi phục | 🤖 tự động | Mỗi quý | Không |
| 8–14 | Lộ trình sau GĐ5: thử mất điện thật, cập nhật an toàn, tách mạng IoT, vận hành, backup ngoài nhà, thay ổ, đăng nhập chung | 👤 + 🤖 | Xem [`ROADMAP.md`](ROADMAP.md) | Tuỳ việc |

---

## Giai đoạn 0 — Khảo sát hiện trạng

**Vì sao:** kế hoạch giả định nhiều thứ (đường dẫn Immich, vị trí Postgres, dung lượng, quyền SSH vào NAS).
Phải biết chính xác trước khi đụng vào dữ liệu.

**0.1 🤖 Cài công cụ và script**

```bash
sudo apt update
sudo apt install -y rsync nfs-common wakeonlan smartmontools jq hdparm curl
cd ~/heomoi && git pull        # hoặc nơi Hermes clone repo này
sudo ./homelab/install.sh
```

restic: kiểm tra `restic version`. Nếu < 0.16 (bản apt của Ubuntu thường cũ), cài bản chính thức:

```bash
RV=0.17.3
curl -fsSL -o /tmp/restic.bz2 "https://github.com/restic/restic/releases/download/v${RV}/restic_${RV}_linux_amd64.bz2"
bunzip2 -f /tmp/restic.bz2 && sudo install -m 0755 /tmp/restic /usr/local/bin/restic && restic version
```

**0.2 🤖 SSH không mật khẩu từ root của server** (script chạy bằng root):

```bash
sudo test -f /root/.ssh/id_ed25519 || sudo ssh-keygen -t ed25519 -N '' -f /root/.ssh/id_ed25519
sudo ssh-copy-id namdo@192.168.1.123        # 👤 nhập mật khẩu NAS một lần
sudo ssh-copy-id namdo@100.84.51.36         # 👤 nhập mật khẩu Mac một lần (Mac: bật Remote Login)
```

**UGOS tự tắt SSH sau một thời gian.** 👤 Bảng điều khiển → Terminal → bật SSH **và tắt tuỳ chọn tự động tắt**.

Thêm vào `/root/.ssh/config` để restic/ssh không bao giờ treo chờ mật khẩu.
Mac dùng IP Tailscale (cố định) thay vì IP LAN (DHCP có thể đổi):

```
Host 192.168.1.123
    BatchMode yes
    ConnectTimeout 10
    ServerAliveInterval 30

Host mac-m2
    HostName 100.84.51.36
    User namdo
    IdentityFile /root/.ssh/id_ed25519
    BatchMode yes
    ConnectTimeout 10
    ServerAliveInterval 30
```

Kiểm tra: `sudo ssh mac-m2 true && sudo ssh namdo@192.168.1.123 true`.

**Sudo không mật khẩu trên NAS (giới hạn đúng 2 lệnh).** 👤 SSH vào NAS bằng `namdo`, tìm đường dẫn thật
(`which smartctl shutdown`), rồi:

```bash
echo 'namdo ALL=(root) NOPASSWD: /usr/sbin/smartctl, /sbin/shutdown' | sudo tee /etc/sudoers.d/homelab
sudo chmod 440 /etc/sudoers.d/homelab && sudo visudo -c
```

(Sửa đường dẫn theo kết quả `which`.) Bản cập nhật UGOS có thể xoá file này — `monitor.sh` sẽ cảnh báo
"không đọc được SMART" khi điều đó xảy ra. Nếu UGOS không cho sửa sudoers: bật thông báo sức khoẻ ổ đĩa trong UGOS thay thế.

**0.3 🤖 Chạy khảo sát**

```bash
sudo /opt/homelab/bin/00-discover.sh
```

Báo cáo: `/var/lib/homelab/reports/discovery-*.md` (đã che bí mật).

**0.4 🤖 Điền cấu hình** `/etc/homelab/homelab.env` từ báo cáo — mọi dòng `CHANGE_ME`:
`MAC_M2_USER`, `RESTIC_REPO_MAC`, `OLD_HDD_PART` (đường dẫn `/dev/disk/by-id/ata-ST3000DM003-…-part1`),
`IMMICH_COMPOSE_DIR`, `IMMICH_UPLOAD_HOST`, `IMMICH_DB_CONTAINER`. Đề xuất bổ sung `BACKUP_PATHS`
(thư mục compose của các stack, config Home Assistant, config Calibre…).

`/etc/homelab/secrets.env`: lấy token Telegram từ script cảnh báo SMART hiện có. Để trống `HC_*` cho đến khi 👤 tạo check.

⛔ **CỔNG 0 — gửi chủ nhà:** báo cáo khảo sát + mục 12 "Việc cần người quyết định" + cấu hình đề xuất. Đặc biệt:
- Dung lượng dữ liệu so với: chỗ trống trên NAS, ổ Mac 1,8TB, ổ backup 3TB.
- Postgres của Immich có nằm trong `/srv/nas` không (nếu có → bước 4.1 bắt buộc).
- Danh sách file SQLite trong `/srv/nas` và đề xuất xử lý từng file.
- Danh sách container sẽ bị dừng khi cutover.
- NAS có `SUDO_NOPASSWD=yes` không (cần cho SMART và lệnh tắt NAS khi mất điện).

---

## Giai đoạn 1 — Bật NFS và sao lưu mồi lên NAS

**Vì sao:** có ngay bản sao thứ 3 trước khi làm bất cứ thay đổi nào, và bản này là "mồi" để GĐ4 chỉ phải chép
phần chênh lệch (vài phút thay vì 5–6 giờ trong lúc dừng dịch vụ).
Dùng NFS thay SMB vì NFS giữ đúng chủ sở hữu/quyền file Linux mà container cần.

**1.1 👤 Trên UGOS** (tên menu có thể khác đôi chút theo phiên bản):
- Bảng điều khiển → Dịch vụ file → **bật NFS**. Kế hoạch dùng **NFSv3** (UGOS không export pseudo-root cho NFSv4).
- Thư mục chia sẻ `data` → Quyền NFS → thêm quy tắc:
  máy khách `192.168.0.88` · đọc/ghi · **squash: không ánh xạ (no mapping / no_root_squash)** · đồng bộ (sync).
- Bật SSH (nếu chưa bật lâu dài).
- (Khuyến nghị) Cho user `namdo` chạy `smartctl` và `shutdown` bằng sudo không mật khẩu.
  Nếu UGOS không cho phép: bật thông báo sức khoẻ ổ đĩa của UGOS (email/app) thay thế.

**1.2 🤖 Kiểm tra NFS** (chỉ mount thử rồi gỡ):

```bash
showmount -e 192.168.1.123            # xác nhận đường dẫn export, sửa NAS_NFS_EXPORT nếu khác
sudo /opt/homelab/bin/setup-nfs.sh test
```

Đạt khi: ghi được, root đổi được chủ sở hữu file, đọc ~110+ MB/s, ghi ~70+ MB/s (export dùng `sync` nên ghi chậm hơn đọc — đúng dự kiến).
Kết quả thực tế 21/11/2026: ghi 75–78 MB/s, đọc 118 MB/s với `vers=3`.

**1.3 🤖 Tạo automount + thư mục + sentinel**

```bash
sudo /opt/homelab/bin/setup-nfs.sh apply
```

**1.4 👤 Healthchecks.io:** tạo check `homelab-seed` (chu kỳ 7 ngày, ân hạn 1 ngày), dán URL vào `HC_SEED`.

**1.5 🤖 Chạy lần đầu bằng tay** (có thể mất 5–6 giờ, chạy buổi tối):

```bash
sudo systemctl start --no-block homelab-seed.service
journalctl -fu homelab-seed.service          # theo dõi
```

**1.6 🤖 Kiểm tra và bật lịch tuần:**

```bash
sudo rsync -aHn --numeric-ids -i --exclude-from=/etc/homelab/excludes.txt /srv/nas/ /mnt/nas-data/homelab/ | grep -v '^\.d\.\.t' | wc -l   # nên = 0 hoặc rất nhỏ
sudo systemctl enable --now homelab-seed.timer
```

Xoá hoặc comment dòng cron cũ "CN 03:00 → NAS /mnt/nas-ugreen (chưa bật)" nếu có, để không trùng.
Cron `backup_to_mac.sh` 02:30 **giữ nguyên** đến giai đoạn 5.

✅ **Xong khi:** `/var/lib/homelab/seed.last_ok` có ngày hôm nay, Healthchecks xanh.

---

## Giai đoạn 2 — UPS và tắt máy có thứ tự

**Thiết bị:** CyberPower **VP1600ELCD** (1600VA/960W, line-interactive, AVR, sóng sin mô phỏng, 2 × 12V 9Ah, cổng USB HID).
Đặt 26/11/2026, giao 5/12/2026.

**Vì sao:** mất điện lúc mdadm/Btrfs/Postgres đang ghi là cách nhanh nhất để hỏng dữ liệu; GĐ3 (rebuild 7–8 giờ) cần UPS.
Sau GĐ4 Immich ghi qua NFS lên NAS → **phải dừng mọi thứ ghi lên NAS trước khi NAS tắt**.

**Thiết kế (thay bản cũ dùng SSH vào NAS — UGOS không cho):**

```
Mất điện ──▶ upssched đếm 3 phút ──(có điện lại → huỷ, không làm gì)
                     │ hết 3 phút
                     ▼
  nut-upssched-cmd.sh (user nut) tạo /run/nut/homelab-fsd-request
                     ▼
  homelab-ups-fsd.path → homelab-ups-fsd.service (root): nut-shutdown.sh fsd
     1. cờ /run/homelab-maintenance   2. dừng mọi container   3. gỡ NFS
     4. chờ NAS tắt hẳn (UGOS đọc "ups0", tự tắt sau 5 phút chạy pin; ping mất 3 lần, tối đa 420 s)
     5. upsmon -c fsd
                     ▼
  server: SHUTDOWNCMD = nut-shutdown.sh final → tắt
                     ▼
  UPS giữ điện ổ cắm thêm 2 giờ (Deco + hộp quang → còn Internet; từ 01/01/2027, trước đó 60 s) rồi cắt · có điện lưới → bật lại
  → NAS + server tự khởi động. Server bật sớm hơn (bấm nút) → homelab-ups-cancel.service huỷ lệnh cắt đang chờ
  (server chờ NAS tối đa 5 phút cho /srv/nas — đã có từ GĐ4)
```

Dự phòng: pin yếu trước khi hết 3 phút (pin chai) → upsmon tự FSD → `final` tự làm bước 1–3.
Lần mất điện ngắn (< 3 phút): chỉ có 2 tin Telegram "mất điện" / "có điện lại", không tắt gì.

**2.0 👤 Khi nhận hàng:** sạc đầy ~8 giờ trước khi cắm thiết bị.

**2.1 👤 Phần cứng:**
- Cụm 3 ổ **"Surge + Battery"**: **homeserver, NAS, Deco chính** (+ hộp NBN qua ổ chia nếu muốn giữ Internet khi mất điện).
  Ổ riêng "Surge" ở dưới: **không** dùng cho thiết bị cần chạy khi mất điện.
- Cáp USB của UPS → **homeserver**.
- **BIOS server** (Lenovo M700 Tiny): *Power → After Power Loss* = **Power On**. UGOS: *Auto power-on when power is supplied* — đã bật.
  Không có màn hình: đổi ngay từ Ubuntu qua driver `think-lmi` (đã làm 08/12/2026, trước đó là *Last State* nên server không tự bật ở cổng 2b):
  `d=/sys/class/firmware-attributes/thinklmi/attributes; echo "Power On" | sudo tee "$d/After Power Loss/current_value"` —
  áp dụng sau lần khởi động lại kế tiếp (`pending_reboot` = 1). Giữ *Enhanced Power Saving Mode* = **Disabled**.
- Thử nhanh: rút điện tường của UPS 1–2 phút × 3 lần → server, NAS, Deco **không** tắt/khởi động lại.
  (NAS nguồn gắn trong mà bị tắt → sóng sin mô phỏng không hợp → trả hàng trong hạn đổi trả.)

**2.2 👤 Cài NUT** (lệnh cần sudo — chủ nhà chạy):

```bash
cd ~/projects/heomoi-homelab && git pull && sudo ./homelab/install.sh
sudo apt install -y nut
sudo nut-scanner -U                                   # phải thấy usbhid-ups, vendorid 0764
sudo cp homelab/nut/{nut.conf,ups.conf,upsd.conf,upsd.users,upsmon.conf,upssched.conf} /etc/nut/
L=$(openssl rand -hex 16); N=$(openssl rand -hex 12)
sudo sed -i "s/CHANGE_ME_LOCAL/$L/" /etc/nut/upsd.users /etc/nut/upsmon.conf
sudo sed -i "s/CHANGE_ME_NAS/$N/" /etc/nut/upsd.users; unset L N
sudo chown root:nut /etc/nut/*.conf /etc/nut/upsd.users && sudo chmod 640 /etc/nut/*.conf /etc/nut/upsd.users
# Telegram cho upssched (user nut) — bot cảnh báo, chép từ secrets.env, không in ra:
sudo sh -c 'grep -E "^TELEGRAM_(BOT_TOKEN|CHAT_ID)=" /etc/homelab/secrets.env > /etc/homelab/telegram.env'
sudo chown root:nut /etc/homelab/telegram.env && sudo chmod 640 /etc/homelab/telegram.env && sudo chmod 711 /etc/homelab
sudo systemctl restart nut-driver.target nut-server nut-monitor
sudo systemctl enable --now homelab-ups-fsd.path
sudo systemctl enable homelab-ups-restore.service           # bật lại container sau khi mất điện (xem 2.5)
upsc ups@localhost | grep -E 'ups.status|battery.charge|battery.runtime|ups.load|ups.model'   # ups.status = OL
```

**2.3 👤 NAS (UGOS → Control Panel → Hardware & Power → tab UPS):**
- UPS type: **Network UPS slave** · NUT host IP `192.168.0.88` · port `3493`.
- Protection mode: **Auto shutdown** · Waiting time: **Custom 5 min** (không chọn "Execute now" — chớp điện vài giây cũng tắt NAS).
- UGOS **không có ô user/mật khẩu và không đăng nhập NUT**: nó chỉ đọc trạng thái của UPS tên cố định **`ups0`**
  (bắt gói tin 06/12: `LIST VAR ups0`). Vì vậy `ups.conf` có thêm `[ups0]` = `dummy-ups` chuyển tiếp từ `ups@localhost`,
  và NAS **không nhận FSD** — nó tự tắt sau 5 phút chạy pin. `upsc -c` sẽ **không** liệt kê NAS; đó là bình thường.
- Vì NAS không nhận FSD, `nut-shutdown.sh fsd` có **bước 4: chờ NAS tắt hẳn** (ping mất 3 lần, tối đa 420 s) rồi mới tắt server,
  để UPS không cắt điện ổ cắm khi NAS đang tắt dở. Có điện lại trong lúc chờ mà NAS vẫn chạy → huỷ tắt, **khởi động lại server**.
- Kiểm: bấm **Check connection** trong UGOS → thành công; trên server `upsc ups0@localhost ups.status` = `OL`.
- **Từ UGOS 1.22.1.0022 (02/01/2027)** trang UPS có thêm ô **Identifier / Username / Password** (bắt buộc điền).
  Đã điền: Identifier **`ups0`**, nối thành công, hiện "CPS VP1600ELCD · On mains power". Đọc trạng thái NUT không cần đăng nhập,
  nên cách chạy như cũ (đọc `ups0`, tự tắt sau 5 phút chạy pin). Cập nhật UGOS xong phải kiểm lại trang này.
- **Lỗi 02/01/2027 (thử mất điện lần 2): NAS không tự tắt.** Sau lần khởi động lại server 01/01, `upsd` lên trước khi có IP LAN,
  bỏ qua `LISTEN 192.168.0.88` và chỉ nghe `127.0.0.1` → NAS không đọc được `ups0`. Sửa:
  `systemd/nut-server.service.d/10-homelab-wait-lan-ip.conf` (chờ mạng và IP LAN, qua `bin/nut-wait-lan-ip.sh`) +
  `monitor.sh storage` báo Telegram hằng giờ nếu `upsd` không nghe trên IP LAN. Kiểm nhanh: `ss -ltn '( sport = :3493 )'` phải có `192.168.0.88:3493`.

**2.4 🤖 Kiểm tra không tắt thật:**

```bash
sudo /opt/homelab/bin/homelab-ops.sh ups-status
sudo /opt/homelab/bin/homelab-ops.sh ups-dry-run       # in đủ 4 bước, không làm gì
sudo -u nut /opt/homelab/bin/nut-upssched-cmd.sh notify_online   # phải nhận Telegram từ bot cảnh báo
upsc ups0@localhost ups.status                         # OL — bản phản chiếu cho UGOS
```

⛔ **CỔNG 2a — 👤 thử mất điện ngắn:** rút điện UPS 1 phút → Telegram "⚡ Mất điện", cắm lại → "✅ Có điện lại". Không gì tắt.

⛔ **CỔNG 2b — 👤 thử thật toàn bộ** (buổi tối rảnh, báo cả nhà mất Internet/Immich ~10 phút):
rút điện UPS và **để rút**: 3 phút → container dừng, NFS gỡ → ~5 phút NAS tự tắt → server thấy NAS tắt → server tắt → ~60 s sau UPS cắt ổ cắm.
Cắm điện lại → ~2 phút sau ổ cắm có điện → NAS + server tự lên → kiểm `cutover.sh status`, `docker ps`, Immich, camera.
Không qua 2b thì chưa tin được UPS. Không lên lại sau khi có điện → kiểm BIOS "After Power Loss" và `offdelay/ondelay`.

**2.5 Bật lại container sau mất điện** (bài học cổng 2b, 08/12/2026): `docker stop` đánh dấu container là "do người dừng",
nên container `restart: unless-stopped` **không tự lên** sau khi server khởi động lại (lần thử: 20/24 container nằm im).
`nut-shutdown.sh` ghi danh sách container đang chạy vào `/var/lib/homelab/ups-stopped-containers` (600) trước khi dừng;
`homelab-ups-restore.service` lúc khởi động chờ NFS tối đa 5 phút rồi `docker start` đúng danh sách đó, báo Telegram, đổi tên file thành `.done-…`.
Có cờ bảo trì thì không bật, chỉ báo. Xem log: `sudo /opt/homelab/bin/homelab-ops.sh logs ups-restore`.
Cũng ở bước 3: dừng các dịch vụ host trong `CUTOVER_STOP_SERVICES` (Samba, cron) trước khi gỡ NFS — lần thử `/srv/nas` báo "device is busy";
nếu vẫn bận, log ghi tiến trình còn giữ (`fuser -vm`) rồi mới gỡ kiểu lazy.

**Gỡ bỏ:** `sudo systemctl disable --now homelab-ups-fsd.path nut-monitor` (server vẫn chạy bình thường, chỉ mất tự tắt).

---

## Giai đoạn 3 — Thay ổ WD Red thứ nhất (trước khi chuyển dữ liệu gốc)

**Vì sao:** rebuild RAID1 bắt ổ còn lại đọc liên tục 7–8 giờ — lúc dễ hỏng ổ già nhất.
Làm **bây giờ**, khi NAS mới chỉ giữ bản mồi, thì nếu ổ còn lại chết cũng không mất dữ liệu gốc.
Thay so le 2 ổ để chúng không cùng tuổi.

**Chọn ổ:** ổ NAS loại **CMR** (WD Red Plus, Seagate IronWolf, Toshiba N300). **Không** dùng WD Red không có chữ "Plus" (SMR).
Cân nhắc 8TB: RAID1 chỉ tăng dung lượng sau khi thay cả 2 ổ, nhưng không phải mua lại khi kho ảnh lớn lên.

**3.1 🤖 Kiểm tra trước:**

```bash
sudo /opt/homelab/bin/nas-precheck.sh before
```

Phải ĐẠT: RAID `[UU]`, không đang resync, UPS chạy. Gửi kèm SMART 2 ổ để 👤 chọn **ổ yếu hơn** để thay trước
(nhiều sector reallocated/pending hơn, hoặc nhiều giờ chạy hơn).

⛔ **CỔNG 3 — 👤 thay ổ trên UGOS** (không dùng `mdadm` bằng tay):
Quản lý lưu trữ → chọn ổ cần thay → tháo ổ (hoặc đánh dấu hỏng) → lắp ổ mới cùng khay → chọn **Sửa chữa / Repair** cho pool.

**3.2 🤖 Theo dõi rebuild** (mỗi 1–2 giờ, không can thiệp):

```bash
sudo /opt/homelab/bin/nas-precheck.sh rebuild
```

**3.3 🤖 Kiểm tra sau:**

```bash
sudo /opt/homelab/bin/nas-precheck.sh after
```

👤 Chạy **scrub Btrfs** trong UGOS sau khi rebuild xong và đặt lịch scrub hằng tháng.
👤 Giữ ổ WD Red cũ (nếu SMART còn tốt) làm ổ backup "nguội" — ghi chú ngày tháo.

---

## Giai đoạn 4 — Cutover: chuyển dữ liệu gốc lên NAS

**Vì sao:** NAS có RAID1 (chịu được hỏng 1 ổ), Btrfs (phát hiện dữ liệu hỏng âm thầm, có snapshot) — an toàn hơn hẳn ổ desktop đơn.

**Cách làm:** giữ nguyên đường dẫn `/srv/nas`. Sau cutover nó là mount NFS từ `NAS:/volume1/data/homelab`;
ổ HDD cũ chuyển sang `/mnt/old-hdd` **chỉ đọc**. Không container nào phải sửa đường dẫn.
Thư mục `/srv/nas` gốc trên SSD bị khoá `chattr +i` → nếu NFS không mount được, **không gì ghi nhầm vào đó**;
Immich sẽ tự từ chối khởi động vì không thấy file `.immich`.

**4.0 🤖 Đưa ảnh gốc Immich từ SSD vào `/srv/nas`** (làm trên HDD trước, cutover sẽ đưa lên NAS cùng mọi thứ khác).

Vì sao: ảnh tải lên từ điện thoại hiện chỉ nằm trên một SSD giá rẻ — đúng loại rủi ro mà kế hoạch này muốn loại bỏ.
Đường dẫn bên trong container không đổi, nên database Immich không phải sửa gì.

Bố cục Immich hiện tại (theo GĐ0) và sau bước này:

| Trong container | Hiện tại (host) | Sau 4.0 (host) | Ghi chú |
|---|---|---|---|
| `/data` (library, upload, profile, backups) | `~/immich/library` — **SSD** | `/srv/nas/immich` | ảnh gốc → NAS |
| `/data/thumbs` | `~/immich/library/thumbs` — SSD | **giữ** `~/immich/library/thumbs` | mount riêng qua override, cần đọc nhanh |
| `/data/encoded-video` | `/srv/nas/share/immich-encoded` — HDD | **không đổi** | mount riêng có sẵn; lên NAS cùng cutover, không backup |
| `/mnt/photos` (thư viện ngoài) | `/srv/nas/share/photos` | **không đổi** | 490 GB ảnh gốc cũ; lên NAS cùng cutover |

```bash
cd /home/namdo/immich
docker inspect immich_server -f '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}'   # xác nhận đúng bảng trên
ls -la library/ && du -sh library/*                    # library upload profile backups thumbs (+ file .immich)
grep -n "encoded-video\|/mnt/photos\|UPLOAD_LOCATION" docker-compose*.yml .env   # mount có sẵn khai báo ở đâu
sudo /opt/homelab/bin/db-dump.sh                       # dump phòng thân
cp .env .env.bak-$(date +%F); cp docker-compose.yml docker-compose.yml.bak-$(date +%F)
docker compose down

sudo mkdir -p /srv/nas/immich
sudo rsync -aH --numeric-ids --info=progress2 --exclude=/thumbs --exclude=/encoded-video library/ /srv/nas/immich/
sudo rsync -aHn --numeric-ids -i --checksum --exclude=/thumbs --exclude=/encoded-video library/ /srv/nas/immich/ | wc -l   # phải = 0
sudo mkdir -p /srv/nas/immich/thumbs /srv/nas/immich/encoded-video   # điểm mount rỗng cho 2 mount riêng
```

Sửa `.env`: `UPLOAD_LOCATION=/srv/nas/immich`. Thêm **chỉ dòng thumbs** từ
`homelab/compose/immich/docker-compose.override.yml.example` vào chỗ đang khai báo mount `encoded-video`
(cùng file compose/override đó). **Không** thêm dòng `encoded-video` thứ hai — trùng đích mount thì compose báo lỗi.

```bash
docker compose config | grep -A12 'immich-server:' | grep -E 'source|target'   # đúng 4 mount như bảng
docker compose up -d && docker compose logs -f immich-server                   # không có lỗi ".immich" / "mount"
```

👤 Mở Immich: xem ảnh cũ (ảnh gốc, không chỉ thumbnail), xem 1 video, tải lên 1 ảnh mới,
kiểm tra file mới xuất hiện trong `/srv/nas/immich/upload/`.
Giữ `~/immich/library/{library,upload,profile}` cũ trên SSD đến hết GĐ4 + 14 ngày rồi mới xoá (⛔ hỏi chủ nhà).
Cập nhật `homelab.env`: `IMMICH_UPLOAD_HOST=/srv/nas/immich`,
`BACKUP_EXCLUDE_PATHS="/srv/nas/share/immich-encoded /srv/nas/immich/thumbs /srv/nas/immich/encoded-video"`.

**4.1 (Không cần — GĐ0 xác nhận Postgres đã ở SSD.)** Giữ lại để tham khảo: database **không bao giờ** được nằm trên NFS:

```bash
cd "$IMMICH_COMPOSE_DIR"
sudo /opt/homelab/bin/db-dump.sh                     # dump phòng thân
docker compose down
sudo mkdir -p /srv/fast/immich/postgres
sudo rsync -aH --numeric-ids <DB_DATA_LOCATION cũ>/ /srv/fast/immich/postgres/
# sửa .env: DB_DATA_LOCATION=/srv/fast/immich/postgres
docker compose up -d && docker compose logs -f database   # kiểm tra Postgres khởi động sạch
```

Giữ thư mục DB cũ đến khi xong GĐ4. Làm tương tự với file SQLite khác mà chủ nhà quyết định chuyển ở cổng 0.

**4.2 🤖 Preflight và đồng bộ trước** (dịch vụ vẫn chạy, làm vào ngày trước hoặc vài giờ trước):

```bash
sudo /opt/homelab/bin/cutover.sh preflight
sudo /opt/homelab/bin/cutover.sh sync          # lặp lại được; lần sau nhanh hơn
```

👤 Trên UGOS: **tắt ngủ đông ổ / tắt máy theo lịch** của NAS — từ giờ NAS phải chạy 24/7.

⛔ **CỔNG 4 — gửi chủ nhà:** kết quả preflight (tất cả ✅), danh sách container sẽ dừng, thời gian dự kiến.
Chỉ tiếp tục khi chủ nhà trả lời "đồng ý cutover". Nên làm buổi tối, ngoài khung 01:30–05:30.

**4.3 🤖 Cutover:**

```bash
sudo CONFIRM=YES /opt/homelab/bin/cutover.sh switch
# Nếu chủ nhà đã chấp nhận file SQLite ở cổng 0:  sudo CONFIRM=YES ACK_SQLITE=yes /opt/homelab/bin/cutover.sh switch
```

Script tự làm: dừng container + `smbd` + `cron` → chép lần cuối (`--delete`) → **so checksum toàn bộ** (có thể mất 3–4 giờ với ~1,5TB) →
gỡ HDD → khoá thư mục → sửa `/etc/fstab` (có bản sao) → mount NFS + HDD chỉ đọc → chạy lại container và dịch vụ → tắt timer seed.
Các Mac đang Time Machine vào share `[timemachine]` sẽ báo lỗi một lần trong lúc này — bình thường.
Bất kỳ bước nào lỗi trước khi đổi mount: dịch vụ chạy lại trên HDD, **không mất gì**. Lỗi ở bước mount: tự quay về bố cục cũ.

**Trước khi switch: tắt mọi job tự khởi động lại container** (job giám sát của Hermes, Watchtower, script tự viết…).
Trong lúc switch, script tạo cờ `/run/homelab-maintenance`; job giám sát phải bỏ qua khi thấy file này.
Nếu container bị bật lại giữa chừng, script tự huỷ trước khi gỡ ổ.

**Thực tế lần chạy 22/11/2026** (924 GB, 130 nghìn file, NFSv3 sync, 1GbE):

| Bước | Thời gian |
|---|---|
| `sync` (chép ~102 GB ảnh Immich sau bước 4.0) | 1 giờ |
| `switch`: chép lần cuối | 37 giây |
| `switch`: so checksum toàn bộ | **4 giờ 39 phút** (10:00 → 14:39) — đọc NAS chỉ ~30 MB/s khi HDD còn đọc song song, ~110 MB/s khi HDD đọc xong |
| Tổng thời gian dịch vụ ngừng | ~4 giờ 40 phút |

Sự cố trong lần chạy: job giám sát của Hermes thấy container tắt nên tự bật lại lúc 13:13. Đã dừng tay; so sánh
`/mnt/old-hdd` với `/srv/nas` sau đó chỉ lệch 5 file `.immich` (khác thời gian, cùng nội dung). Từ đó thêm cờ bảo trì
và bước tự huỷ ở trên.

Sau switch, luôn so lại ổ cũ với NAS và kiểm tra Immich đang đọc từ NFS:

```bash
sudo rsync -aHn --numeric-ids -i --exclude-from=/etc/homelab/excludes.txt /mnt/old-hdd/ /srv/nas/ | grep -v '^\.d\.\.t'
docker exec immich_server stat -f -c %T /data      # phải ra nfs
```

**4.4 🤖 Kiểm tra sau cutover:**

```bash
sudo /opt/homelab/bin/cutover.sh status
findmnt /srv/nas                 # phải là nfs từ 192.168.1.123
docker ps                        # mọi container Up, không restart liên tục
docker logs --tail 50 immich_server
```

👤 Kiểm tra thực tế: mở Immich xem album cũ, **tải lên 1 ảnh mới từ điện thoại**, mở share `[share]` từ Mac,
finance-dashboard hiển thị báo cáo, Time Machine chạy được một lần.

🤖 Cron `backup_to_mac.sh` lúc 02:30 **giữ nguyên**. Nếu nó đọc `~/immich/library` thì sửa nguồn thành `/srv/nas/immich`
(sau bước 4.0) — đây là bản sao thứ 3 trong thời gian chờ GĐ5.

**Đường lui (trong 14 ngày đầu):**

```bash
sudo CONFIRM=YES /opt/homelab/bin/cutover.sh rollback
```

Chép các file mới từ NAS về HDD (không xoá gì), khôi phục fstab, chạy lại dịch vụ trên HDD.

✅ **Xong khi:** chạy ổn định ≥ 14 ngày, không lỗi trong log Immich, Healthchecks xanh.

---

## Giai đoạn 5 — Backup restic, snapshot, giám sát

> **Tiến độ (22/12/2026):** 5.1 ✅ (snapshot UGOS hằng giờ, giữ 3 ngày) · 5.3 ✅ cổng 5a 21/12 (ổ 3TB → `/srv/backup`, spindown trong `hdparm.conf`) ·
> 5.4 ✅ kho local tạo 21/12, snapshot đầu 803 GiB / 3 giờ 37 phút, diễn tập 20/20 file khớp + dump Immich đọc được, mật khẩu restic đã
> đổi khoá 22/12 (mật khẩu cũ lộ trong chat — đã xoá khỏi kho) và lưu trong trình quản lý mật khẩu, timer 02:30 bật, `HC_BACKUP_LOCAL` có.
> 5.5 🟡 (29/12): cron `backup_to_mac.sh` tắt 27/12; kho Mac `118bf88b` tạo 27/12, snapshot đầu 805 GiB / ~10 giờ 40 phút qua SFTP
> (~14–23 MB/s, giới hạn của SFTP, không phải mạng); `check --read-data-subset=2%` không lỗi; timer 04:00 bật 29/12; `HC_BACKUP_MAC` có.
> **Đổi thứ tự so với kế hoạch:** ổ Mac đủ chỗ cho cả hai nên bản rsync cũ được **giữ lại** tới khi restic Mac chạy ổn ≥ 2 đêm,
> rồi mới qua cổng 5c xoá. Ổ Mac ở ~80% tới lúc đó (cảnh báo `mac-space` là dự kiến).
> 5.6 🟡 (30/12): root SSH vào NAS bằng key (`from="192.168.0.88"`), sudoers NAS chỉ cho `smartctl`; `nas-health` chạy đạt — RAID `[UU]`,
> SMART 5/197/198/199 = 0 trên cả 2 ổ WD Red (mốc lưu trong `/var/lib/homelab`); bật timer `maintain` (CN 06:00), `nas-health` (08:10),
> `restore-drill` (quý); `HC_MAINTAIN`, `HC_MONITOR` đã ghi 30/12.
> 29/12: xoá dự án `ffp` (bản lưu `Data/archive/ffp/`), bỏ `/home/namdo/ffp` khỏi `BACKUP_PATHS` (còn 21 đường dẫn).
> Cổng 5c ✅ (31/12): 2 đêm restic Mac đạt (30, 31/12, ~4 phút/đêm, tự gỡ ổ). Trước khi xoá đã so tên file bản rsync ↔ NAS: 225 file
> (375 MiB, `immich-library` 152 + `immich-upload` 73) chỉ còn trên Mac → chép giữ vào `immich-backup/_rescued/` (225/225 khớp sha256);
> 20/20 ảnh lấy từ kho Mac khớp NAS. Xoá 8 thư mục (~790 GB), giữ `_rescued`, `config`, `db`, `_history` (~19 GB); ổ Mac còn 38%.
> Xoá thư viện Immich cũ trên SSD ✅ (31/12): Immich chỉ mount `/srv/nas/immich` (riêng `thumbs` vẫn trên SSD, giữ nguyên); 152 file
> chỉ có trên SSD (216 MiB, trùng `_rescued` trên Mac) chép sang `Data/archive/immich-rescued-2026-12-31/` (rsync -c: 0 khác); xoá 90 GB,
> SSD từ 29% → 19%. **GĐ5 hoàn tất.**
> Sau GĐ5 (31/12): bản rsync cũ từng chép cả `/home/namdo`; restic chỉ chép 16 thư mục chọn sẵn → đổi `BACKUP_PATHS` sang cả
> `/home/namdo` (tăng ~1,2 GiB), loại cache/venv/`node_modules`/`backup-tmp`; `db-dump.sh` dump thêm crontab, `docker inspect`
> (bỏ Env) và bản nhất quán của `~/.hermes/state.db` vào `$DUMP_DIR/host`. Chạy thử local 31/12: snapshot `26b16be8`, 156.866 file,
> +7,6 GiB (có output epub ~4 GiB giữ lại), đọc lại toàn bộ 813 GiB mất 2h10 vì đổi danh sách đường dẫn (chỉ lần đầu).
> **Sự cố quyền 22/12:** sau khi đổi quyền share cho user `usermedia` trên UGOS, hàng chục nghìn file hiện mode `000` qua NFSv3
> Đã xác minh 29/12 trên một file thật (`HE150_MP3s_compressed.zip`): **trên NAS vẫn `777`**, ctime 22/12 không đổi, file có ACL riêng
> của UGOS (dấu `+`) → mode `000` là cách UGOS báo quyền qua NFS cho file mang ACL, **không phải dữ liệu bị đổi**. Root đọc được
> (export `no_root_squash`) nên restic và Immich không ảnh hưởng; tiến trình chạy bằng `namdo` thì bị từ chối. Quyết định: chấp nhận,
> **không `chmod`, không áp lại quyền trên UGOS** (làm vậy chỉ kích thêm file); việc nào cần đọc NAS phải chạy bằng root hoặc qua SMB.
> Cache restic: `/var/cache/homelab-restic` (unit systemd không có `$HOME`).

**Vì sao:** rsync ghi đè → file hỏng/bị mã hoá sẽ đè lên bản tốt. restic giữ nhiều phiên bản (7 ngày, 4 tuần, 12 tháng),
loại bỏ dữ liệu trùng (dedup), và kiểm tra được tính toàn vẹn. Snapshot Btrfs trên NAS cho phép lấy lại file xoá nhầm trong vài giây.

**Lưu ý dung lượng:** cần backup ~620 GB trong `/srv/nas` (đã trừ `immich-encoded`) + vài chục GB trên SSD — vừa ổ 3TB lẫn Mac 1,8TB.
Không backup `[timemachine]` (là backup của Mac, đã có ở nơi khác): thêm đường dẫn của nó vào `BACKUP_EXCLUDE_PATHS`.

**Thứ tự quan trọng vì Mac chỉ có 1,8TB:** làm kho local trước → xác nhận → mới xoá bản rsync cũ trên Mac để lấy chỗ cho kho restic.

**5.1 👤 Snapshot Btrfs trên UGOS** cho share `data` (nếu UGOS hỗ trợ): hằng giờ giữ 24, hằng ngày giữ 14, hằng tuần giữ 8.
🤖 Sau khi bật: `ls -la /srv/nas /mnt/nas-data` để xem thư mục snapshot có lộ ra qua NFS không và tên gì; nếu tên khác các mẫu
trong `config/restic-excludes.txt` và `config/excludes.txt` thì thêm vào (tránh backup snapshot nhiều lần).

**5.2 👤 Healthchecks.io:** tạo các check và dán URL vào `secrets.env`:

| Check | Biến | Chu kỳ | Ân hạn |
|---|---|---|---|
| homelab-backup-local | `HC_BACKUP_LOCAL` | 1 ngày | 3 giờ |
| homelab-backup-mac | `HC_BACKUP_MAC` | 1 ngày | 3 giờ |
| homelab-maintain | `HC_MAINTAIN` | 7 ngày | 1 ngày |
| homelab-monitor | `HC_MONITOR` | 1 giờ | 30 phút |

**5.3 🤖 Format HDD 3TB thành ổ backup** (sau cutover ≥ 14 ngày):

⛔ **CỔNG 5a — chủ nhà xác nhận:** "đồng ý xoá ổ HDD cũ" + đường dẫn partition đúng như trong `homelab.env`.

```bash
sudo CONFIRM_DEVICE=/dev/disk/by-id/ata-ST3000DM003-...-part1 /opt/homelab/bin/prepare-backup-disk.sh
echo '/dev/disk/by-id/ata-ST3000DM003-...  { spindown_time = 241 }' | sudo tee -a /etc/hdparm.conf   # đĩa, không phải partition
```

Script tự từ chối nếu: sai đường dẫn, không phải ổ ST3000DM003, dữ liệu gốc chưa ở NAS, hoặc cutover chưa đủ 14 ngày.

**5.4 🤖 Kho restic local:**

```bash
sudo /opt/homelab/bin/restic-init.sh local
```

⛔ **CỔNG 5b — 👤 sao lưu mật khẩu restic** vào trình quản lý mật khẩu (`sudo cat /etc/homelab/restic.pass`).
**Mất file này = mất toàn bộ backup.** Hermes không được tự in mật khẩu vào chat/báo cáo — chủ nhà tự chạy lệnh trên.

```bash
sudo systemctl start homelab-backup-local.service      # lần đầu: vài giờ
journalctl -u homelab-backup-local.service --no-pager | tail -30
sudo restic -r /srv/backup/restic --password-file /etc/homelab/restic.pass snapshots
sudo systemctl enable --now homelab-backup-local.timer
```

**5.5 🤖 Chuyển Mac M2 từ rsync sang restic** (sau khi 5.4 đã chạy thành công ≥ 2 đêm):

⛔ **CỔNG 5c — chủ nhà xác nhận** xoá bản rsync cũ `/Volumes/Backup/immich-backup` (gồm cả `_history`) trên Mac.

1. Tắt dòng cron `backup_to_mac.sh` 02:30 (comment lại, ghi chú ngày).
2. Điền `MAC_BACKUP_VOLUME` = Volume UUID của ổ "Backup" (`ssh mac-m2 diskutil info /Volumes/Backup | grep 'Volume UUID'` khi ổ đang mount).
3. Xoá `/Volumes/Backup/immich-backup` trên Mac (chỉ đúng thư mục này).
3. Khởi tạo và chạy:

```bash
ssh mac-m2 "/usr/sbin/diskutil mount <MAC_BACKUP_VOLUME>"   # kho mac cần ổ đang mount khi init
sudo /opt/homelab/bin/restic-init.sh mac
sudo systemctl start homelab-backup-mac.service              # script tự mount/gỡ ổ từ đây trở đi
sudo systemctl enable --now homelab-backup-mac.timer
```

Trong lúc giữa bước 2 và khi backup Mac đầu tiên xong, vẫn có: NAS (RAID1 + snapshot) + kho restic local.

**5.6 🤖 Bảo trì và giám sát:**

```bash
sudo systemctl enable --now homelab-maintain.timer homelab-monitor-storage.timer homelab-nas-health.timer
sudo /opt/homelab/bin/monitor.sh storage && sudo /opt/homelab/bin/monitor.sh nas-health
```

Cập nhật script "mount guard 15 phút" hiện có: kiểm tra `/srv/nas` là NFS **và** có file `.nas-homelab-sentinel`.
Cảnh báo SMART của ổ 3TB (ID 5/197/198/199) **giữ nguyên** — ổ backup chết mà không ai biết là bẫy phổ biến nhất.
👤 Trong Uptime Kuma (Pi VN): thêm monitor TCP `192.168.1.123:2049` qua Tailscale nếu NAS truy cập được, hoặc dựa vào `HC_MONITOR`.

✅ **Xong khi:** cả 2 kho có snapshot đêm qua, Healthchecks xanh hết, `monitor.sh` không báo lỗi.

---

## Giai đoạn 6 — Thay ổ WD Red thứ hai (2–3 tháng sau GĐ3)

Giống GĐ3, thêm điều kiện: `nas-precheck.sh before` yêu cầu backup local thành công trong 48 giờ (vì NAS giờ giữ dữ liệu gốc).

```bash
sudo /opt/homelab/bin/nas-precheck.sh before
# ⛔ 👤 thay ổ trên UGOS
sudo /opt/homelab/bin/nas-precheck.sh rebuild
sudo /opt/homelab/bin/nas-precheck.sh after
```

Nếu mua ổ lớn hơn: sau khi cả 2 ổ đã thay, 👤 mở rộng pool/volume trong UGOS. Xoá file `/var/lib/homelab/smart-<serial-cũ>-*`.

---

## Giai đoạn 7 — Diễn tập khôi phục (mỗi quý)

**Vì sao:** backup chưa từng thử khôi phục thì không đáng tin.

```bash
sudo systemctl enable --now homelab-restore-drill.timer    # 15/1, 15/4, 15/7, 15/10 lúc 10:00
sudo /opt/homelab/bin/restore-drill.sh local               # chạy thử ngay
```

Lấy ngẫu nhiên 20 file từ snapshot mới nhất so SHA-256 với file đang có, kiểm tra bản dump DB Immich giải nén được. Kết quả gửi Telegram.
👤 Mỗi năm một lần: khôi phục thử một album Immich hoàn chỉnh (ảnh + dump DB) ra máy khác.

---

## 6. Lịch chạy sau khi hoàn tất

| Giờ | Việc | Thay thế |
|---|---|---|
| Hằng giờ | `homelab-monitor-storage` | — |
| 02:30 hằng đêm | `homelab-backup-local` (restic → HDD 3TB) | cron rsync → Mac 02:30 |
| 04:00 hằng đêm | `homelab-backup-mac` (restic → Mac M2) | — |
| 08:10 hằng ngày | `homelab-nas-health` (RAID + SMART NAS) | — |
| CN 06:00 | `homelab-maintain` (prune + check 5%) | — |
| Mỗi quý | `homelab-restore-drill` | — |
| ~~CN 03:00~~ | ~~`homelab-seed`~~ | tự tắt sau cutover |
| ~~02:30~~ | ~~`backup_to_mac.sh` (cron cũ)~~ | thay bằng `homelab-backup-mac` ở GĐ5 |

## 7. Xử lý sự cố nhanh

| Triệu chứng | Kiểm tra | Xử lý |
|---|---|---|
| Immich lỗi, không thấy ảnh | `findmnt /srv/nas` | NAS tắt/mạng rớt → bật NAS, `sudo mount /srv/nas`, `docker restart immich_server` |
| `mount /srv/nas` treo | `ping 192.168.1.123`, `rpcinfo -p 192.168.1.123` | NFS trên UGOS bị tắt/quy tắc IP sai |
| Backup báo "không phải NFS có sentinel" | `ls -la /srv/nas/.nas-homelab-sentinel` | Đúng thiết kế: không backup thư mục rỗng. Sửa mount trước |
| restic báo khoá kho | `restic -r ... list locks` | Chỉ khi chắc không còn restic nào chạy: `restic -r ... unlock` |
| RAID degraded | `nas-precheck.sh rebuild` | Đảm bảo backup local mới → thay ổ theo GĐ6 |
| Mất điện | Telegram ONBATT | Tự động; sau khi có điện: bật NAS trước, rồi server |

## 8. Thứ tự bật lại sau khi tắt toàn bộ

**NAS trước → chờ UGOS lên hẳn (~3 phút) → server.** Khi mất điện (chưa có UPS) cả hai tự khởi động cùng lúc:
`/srv/nas` tự thử lại tới 5 phút chờ NAS (`retry=5`), Docker chờ theo. Nếu NAS lâu hơn thế,
chạy `sudo mount /srv/nas && docker restart immich_server` (và các container dùng `/srv/nas`).

👤 Trong BIOS server và cài đặt nguồn UGOS: bật **tự khởi động lại khi có điện trở lại** (AC power recovery / Restore on AC power loss).

---

## 9. Bảo mật và giám sát — hiện trạng sau rà soát 28/11/2026

Mốc đối chiếu cho lần rà sau. Rà lại **mỗi quý** hoặc **mỗi khi thêm dịch vụ mới**: `sudo /opt/homelab/bin/homelab-ops.sh ports`, so với bảng 9.3.

### 9.1 Mô hình đe doạ

- Từ Internet **không vào được**: Deco không port-forward, UPnP tắt.
- Rủi ro thật nằm **trong nhà**: camera và thiết bị IoT dùng chung LAN với server, thiết bị của khách, và các máy trong tailnet.
- Vì vậy nguyên tắc là: **mọi dịch vụ nghe ngoài 127.0.0.1 phải có đăng nhập**, trừ khi giao thức không có (DNS, mDNS, Matter) hoặc đã ghi ở 9.4.
- **UFW đang tắt và hoãn đến phase C** (tách mạng IoT, xem `home-devices/README.md`). Bật UFW chung với Docker, HomeKit (mDNS) và Matter (UDP ngẫu nhiên) dễ làm hỏng dịch vụ. Lưu ý: cổng Docker publish đi vòng qua UFW. Nếu sau này bật UFW thì phải thêm luật vào chain `DOCKER-USER`.

### 9.2 Đã áp dụng

| Hạng mục | Cấu hình | Ghi chú vận hành |
|---|---|---|
| **SSH** | `/etc/ssh/sshd_config.d/10-hardening.conf`: `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, `PermitRootLogin no`. File này đọc trước `50-cloud-init.conf` nên thắng | Thêm thiết bị mới: tạo key ED25519 trên thiết bị → từ một máy đang vào được, dán public key vào `~/.ssh/authorized_keys`. Gỡ: xoá file rồi `systemctl reload ssh`. Bàn phím và màn hình cắm trực tiếp vẫn đăng nhập bằng mật khẩu |
| **Dozzle :8082** | `DOZZLE_AUTH_PROVIDER=simple` với `dozzle-data/users.yml` (bcrypt, 600). Đọc Docker qua `DOCKER_HOST=tcp://dockerproxy:2375`, không mount `docker.sock` | Proxy `dockerproxy` chỉ đọc: `CONTAINERS=1`, `INFO=1`, `POST=0`. Đổi mật khẩu: tạo lại `users.yml` bằng `htpasswd -niBC 12` qua stdin. Hermes không đọc `dozzle-data/` |
| **Homepage → Beszel** | Bỏ widget Beszel. Ô Beszel chỉ là liên kết kèm `siteMonitor` `/api/health` | Widget Beszel của Homepage (version 2) bắt buộc dùng tài khoản **superuser** PocketBase, nên không cấp. CPU/RAM/ổ đĩa đã có ở thanh tài nguyên của Homepage |
| **Uptime Kuma** (Pi VN `100.105.36.109:3001`) | Admin `namdo`, **bật 2FA**. **Không lưu tài khoản Kuma trên server** (`~/.config/kuma.env` chỉ có `KUMA_PUSH_TOKEN`) | Mọi thay đổi Kuma do chủ nhà làm qua UI. Monitor mới phải được thêm vào Status Page **Home Lab** (slug `homelab`), vì widget Homepage chỉ đếm monitor trong trang đó. Tailscale SSH vào Pi ở chế độ *check*: phải xác nhận qua `login.tailscale.com` |
| **Healthchecks** (healthchecks.io) | 10 check, tz Australia/Melbourne. Link ping ở `~/.config/healthchecks-pings.env` (600), key API ở `~/.config/healthchecks.env` (600), Homepage dùng key **read-only** | Gắn job: `~/scripts/hc_run.sh HC_PING_<TÊN> -- <lệnh>`. `hc_run.sh` gửi `/start`, không export link ping sang job con, và URL không xuất hiện trong `ps`. Job theo dõi chỉ báo **liveness** (fail khi crash hoặc Traceback), riêng `secret-scan-weekly` fail khi có phát hiện |
| **Git và quét bí mật** | Hook pre-commit/post-commit quét bí mật (fail-closed) và **chặn file > 5 MB** ở `~/scripts`, `~/.hermes/scripts`, `~/.hermes/skills`, `~/projects/heomoi-homelab`. Quét toàn bộ hằng tuần (CN 09:00) | Cấm `--no-verify`. Báo nhầm thì **sửa nội dung** (ví dụ ghép chuỗi trong test), **không** thêm allowlist hay nới luật. `~/.hermes/skills` là repo chỉ local |
| **ha-fusion :5050** | `~/projects/ha-fusion`, image `ghcr.io/knowald/ha-fusion` **khoá theo digest** trong compose, `HASS_URL` nội bộ | Dự án nhỏ, một người duy trì: chỉ nâng cấp khi chủ động (đọc changelog, kéo bản mới, ghi digest mới). Mỗi trình duyệt phải đăng nhập HA. Dashboard thẻ trong HA (`dashboard-nha`) giữ làm dự phòng |
| **Bản clone repo này trên server** | `~/projects/heomoi-homelab`: cập nhật bằng `git pull` (merge, `pull.rebase=false`). Server **không có và không được có** quyền push GitHub | Tài liệu thực hiện của Hermes ở `home-devices/EXECUTION-LOG.md`. Nhánh `hermes-backup-20261128` giữ 12 commit cũ. `compose/.env` không track |

**Phân vai giám sát:**
- **Kuma** trả lời câu hỏi "dịch vụ có đang sống không", nhìn từ ngoài nhà (Pi VN).
- **Healthchecks** trả lời câu hỏi "job định kỳ có chạy đến cuối không".
- **Beszel** hiện tài nguyên máy.
- **Telegram (bot cảnh báo)** là kênh báo chung. Job theo dõi tự báo vấn đề qua Telegram, nên Healthchecks không báo trùng.

### 9.3 Bảng cổng (28/11/2026)

| Cổng | Dịch vụ | Nghe ở | Đăng nhập | Quyết định |
|---|---|---|---|---|
| 22/tcp | sshd | mọi interface | chỉ key | Giữ |
| 53 | Pi-hole DNS | mọi interface | — (DNS) | Giữ |
| 80, 443/tcp | Pi-hole admin | mọi interface | có | Giữ |
| 111, statd (cổng động) | rpcbind / rpc.statd | mọi interface | — | **Giữ**: NFSv3 của `/srv/nas` cần để khoá file |
| 445/tcp | Samba | mọi interface | có | Giữ |
| 1400/tcp, 1900/udp | Home Assistant (Sonos event, SSDP) | LAN | — | **Giữ**: Sonos trong HA cần |
| 2283/tcp | Immich | mọi interface | có | Giữ |
| 3000/tcp | Homepage | LAN + Tailscale | **không** | Chấp nhận (9.4) |
| 5353/udp, UDP cao | HA / matter-server (mDNS, Matter) | mọi interface | — | Giữ |
| 8081/tcp | finance-dashboard | mọi interface | basic auth (HTTP) | Giữ, có thể chuyển sang chỉ Tailscale |
| 8082/tcp | Dozzle | LAN + Tailscale | **có** (từ 28/11) | Giữ |
| 5050/tcp | ha-fusion (dashboard HA) | LAN + Tailscale | đăng nhập HA (kiểm 28/11, cửa sổ ẩn danh) | Giữ. Image khoá theo digest; nâng cấp chủ động. Layout (`data/dashboard.yaml`) có thể không được bảo vệ ở phía server — chỉ là bố cục, không điều khiển được thiết bị |
| 8083/tcp | calibre-web | mọi interface | mật khẩu mặc định | Chấp nhận (9.4) |
| 8090/tcp | Beszel hub | LAN + Tailscale | có | Giữ |
| 8123/tcp | Home Assistant | mọi interface | có | Giữ (HomeKit và app cần LAN) |
| 8384/tcp | Syncthing GUI | mọi interface | có | Giữ, có thể chuyển sang chỉ Tailscale |
| 8555/udp, 18555/tcp | WebRTC (go2rtc / go2rtc trong HA) | LAN + Tailscale | — | Giữ: chỉ là cổng media, signaling qua API có đăng nhập hoặc chỉ nghe localhost |
| 13378/tcp | audiobookshelf | mọi interface | có | Giữ |
| 21027, 22000 | Syncthing (giao thức) | mọi interface | device ID | Giữ |
| 21064–21074/tcp | HomeKit (HA) | mọi interface | pair HAP | Giữ |
| 45876/tcp | beszel-agent | mọi interface | khoá hub | Giữ |
| 1984, 8554, 18554/tcp | go2rtc API/RTSP | 127.0.0.1 | — | Giữ |
| 5432–5434/tcp | Postgres ×3 | 127.0.0.1 | có | Giữ |
| 5580/tcp | matter-server | 127.0.0.1 | — | Giữ |
| 8080/tcp | ffp_api | 127.0.0.1 | — | Giữ (đang lỗi 500, việc riêng) |

### 9.4 Rủi ro đã chấp nhận hoặc hoãn

| Mục | Rủi ro | Quyết định |
|---|---|---|
| calibre-web :8083 mật khẩu admin mặc định | Thiết bị trong LAN đăng nhập admin được. Phạm vi chỉ là thư viện sách | Chủ nhà chấp nhận 28/11. Lần rà sau chỉ ghi "đã chấp nhận" |
| Homepage :3000 không đăng nhập | Lộ danh sách dịch vụ và số liệu. Key API dùng phía server, không xuống trình duyệt | Chấp nhận |
| UFW tắt | Mọi cổng ở 9.3 vào được từ LAN | Hoãn đến phase C (tách mạng IoT) |
| finance :8081 basic auth qua HTTP | Mật khẩu đi dạng rõ trong LAN | Cân nhắc chuyển sang chỉ Tailscale |
