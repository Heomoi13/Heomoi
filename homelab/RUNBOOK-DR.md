# Runbook dựng lại homelab sau sự cố (GĐ8.2)

Soạn 31/12/2026, sau GĐ5. Dùng khi **SSD server chết**, phải **thay máy server**, hoặc **NAS hỏng**.
Repo này public: tài liệu chỉ ghi **tên** bí mật và nơi cất, **không ghi giá trị**.

Đọc mục 1 và mục 2 **ngay bây giờ**, lúc chưa có sự cố. Những mục còn lại để dùng khi cần.

---

## 1. Nguyên tắc: muốn khôi phục được thì cần gì

Gần như mọi thứ của server đều nằm trong restic: cấu hình `/etc`, cả `/home/namdo` (dự án, compose, `.hermes`, `.ssh`,
`.config`), dump database, crontab, danh sách container. Vì vậy khi mất server, chỉ cần **3 thứ**:

1. **Mật khẩu restic.** Thiếu nó thì **cả 2 kho backup đều vô dụng**. Trên server, nó nằm ở `/etc/homelab/restic.pass`,
   và file này **được loại khỏi backup**: kho backup không thể chứa chìa khoá của chính nó.
2. **Một kho restic còn đọc được.** Có 2 nơi:
   - ổ USB 3TB cắm vào server (`/srv/backup/restic`). Đây là ổ ext4, cắm sang máy Linux nào cũng đọc được;
   - ổ Backup trên Mac mini (`/Volumes/Backup/restic`). Mac tự đọc được nếu cài `restic` (`brew install restic`), không cần server.
3. **Mật khẩu đăng nhập** của Mac mini, NAS (UGOS) và tài khoản Tailscale, để cấp lại quyền SSH cho server mới.

Những thứ khác (token Telegram, API key, mật khẩu database) **đã nằm trong backup**, hoặc tạo lại được từ trang web của dịch vụ.

## 2. Danh sách bí mật ⛔ 👤 kiểm ngay

Với mỗi dòng có cột cuối "**Có**", hãy kiểm là bạn **đã có bản ở ngoài server**: Passwords trên iPhone/Mac, hoặc giấy cất kỹ.

| # | Bí mật | Dùng để | Đang ở | Có trong restic? | Phải có bản ngoài server? |
|---|---|---|---|---|---|
| 1 | **Mật khẩu restic** | mở cả 2 kho backup | `/etc/homelab/restic.pass` | **Không** (cố ý) | **Có — quan trọng nhất** |
| 2 | Mật khẩu Ubuntu của `namdo` | `sudo` trên server | trí nhớ | — | **Có** |
| 3 | Mật khẩu UGOS (NAS) của `namdo` | vào NAS, cấp lại key SSH, sửa NFS | trí nhớ | — | **Có** |
| 4 | Mật khẩu đăng nhập Mac mini | `sudo`, cấp lại key SSH cho server | trí nhớ | — | **Có** |
| 5 | Tài khoản Tailscale | thêm server mới vào tailnet | trình duyệt/điện thoại | — | **Có** (và 2FA nếu bật) |
| 6 | Tài khoản Healthchecks.io | lấy lại link ping (`HC_*`) | — | link ping có trong `/etc/homelab/secrets.env` | **Có** (đăng nhập) |
| 7 | Token bot Telegram (cảnh báo, Hermes) | Telegram | `secrets.env`, `~/.hermes/.env` | Có | Không — tạo lại được qua BotFather |
| 8 | API key của các mô hình AI cho Hermes | Hermes | `~/.hermes/.env` | Có | Không — tạo lại được trên trang nhà cung cấp |
| 9 | Mật khẩu database Immich, knowledge_db | Postgres | `.env` của từng stack compose | Có | Không |
| 10 | Tài khoản admin Immich | đăng nhập web | database Immich | Có (dump DB) | Nên có |
| 11 | Tài khoản Home Assistant | đăng nhập HA | bản backup HA | Có | Nên có |
| 12 | Mật khẩu Pi-hole admin | trang quản trị DNS | `/etc/pihole` | Có | Không |
| 13 | Mật khẩu Dozzle, Syncthing, audiobookshelf, Beszel | web nội bộ | thư mục dữ liệu của từng dịch vụ | Có | Không |
| 14 | Mật khẩu UPS (`upsd.users`) | NUT | `/etc/nut` | Có | Không |
| 15 | Tài khoản Uptime Kuma + 2FA | Kuma trên Pi VN | Pi VN (không phụ thuộc server) | — | Nên có |
| 16 | Key SSH của root (`/root/.ssh/id_ed25519`) | backup sang Mac, kiểm NAS | `/root/.ssh` | **Không** (`/root` chưa backup) | Không — tạo key mới, xem 4.11 |
| 17 | Tài khoản GitHub | sửa repo này | — | — | Nên có (repo public, clone không cần đăng nhập) |
| 18 | Key SSH của bạn để vào Mac (`macmini_ed25519`) + passphrase | SSH từ iMac/điện thoại | máy của bạn | — | Nên có |
| 19 | Token Home Assistant (long-lived), API key Immich | script của Hermes | `~/.config/ha.env`, `~/.config/immich/api_key` | Có | Không — tạo lại trong HA/Immich |
| 20 | Google OAuth của Hermes | Gmail/Drive cho Hermes | `~/.hermes/google_*.json` | Có | Không — cấp quyền lại |
| 21 | (GĐ12) Application key Backblaze B2 | kho restic ngoài nhà | `secrets.env` | Có | **Có**, khi làm GĐ12 |

Nơi cất cụ thể của từng bí mật (không công khai) ghi ở `~/.hermes/notes/runbook-secrets.md` (600, không commit).

**Xong mục này khi:** dòng 1–6 đều đã có bản ngoài server, và bạn đã thử mở bản mật khẩu restic ở đó (copy đúng, không thiếu ký tự).

## 2b. Chuẩn bị sẵn từ bây giờ

- 1 USB cài **Ubuntu Server 24.04**, để cạnh server.
- Bản in hoặc file của runbook này **trên máy khác** (iMac, điện thoại). Lúc server chết thì không mở được repo trên server.
- Kiểm backup restic còn mới (≤ 24 giờ): báo cáo 07:30 im lặng nghĩa là đạt.

**Xong việc khôi phục khi:** container chạy đủ như `docker-ps.txt`, `/srv/nas` mount NFS, UPS `OL`, backup đêm đầu tiên đạt,
và Healthchecks xanh. Thời gian ước tính:

| Giai đoạn | Thời gian |
|---|---|
| Cài Ubuntu, mạng, Tailscale | 40–60 phút |
| Mount NAS, ổ backup, đặt mật khẩu restic | 20 phút |
| Khôi phục `/etc`, `/home/namdo`, dump (~20 GiB) | 10–20 phút |
| Docker, các stack, HA, Immich | 60–90 phút |
| NUT, Hermes, crontab, giám sát | 60 phút |
| Chỉ khi NAS cũng mất: khôi phục `/srv/nas` (~806 GiB) | 3–8 giờ |

## 3. Chọn tình huống

| Tình huống | Dữ liệu gốc (NAS) | Đi tới |
|---|---|---|
| **A.** SSD server chết, hoặc thay máy server | còn nguyên | Mục 4 |
| **B.** NAS hỏng (máy hoặc cả 2 ổ) | mất | Mục 5 |
| **C.** Mất cả nhà (cháy, trộm, ngập) | mất, cùng ổ USB | Mục 6 |

---

## 4. Tình huống A — dựng lại server

Ước tính: **3–4 giờ làm tay**, cộng vài giờ Immich tự tạo lại thumbnail ở chế độ nền.
NAS vẫn chạy, nên ảnh và tài liệu **không bị mất**. Trong lúc dựng lại, chỉ các dịch vụ trên server tạm ngừng.

### 4.1 Cài Ubuntu
- Ubuntu Server **24.04 LTS**, hostname **`homeserver`**, user đầu tiên **`namdo`**. User này phải có **uid 1000**: file trong
  backup thuộc uid 1000, và NAS cũng nhận diện theo số uid.
- Giữ **đúng IP LAN `192.168.0.88`**:
  - NFS trên NAS chỉ cho phép IP này;
  - key SSH trên Mac và NAS có điều kiện `from=` cũng theo IP này.
  Máy mới có card mạng khác thì sửa DHCP reservation trên Deco sang MAC mới.
- Lúc cài: chỉ chọn **OpenSSH** (không cài snap hay desktop), SSD ≥ 480 GB dùng LVM, múi giờ **Australia/Melbourne**.
- **BIOS**: *Power → After Power Loss* = **Power On** (bắt buộc để tự bật sau mất điện, xem README GĐ2).
- Từ iMac, dán public key của bạn vào `~/.ssh/authorized_keys`.

### 4.2 Cài gói cơ bản
```bash
sudo apt update && sudo apt install -y nfs-common restic jq smartmontools nut sqlite3 rsync git curl
```
Docker: cài theo hướng dẫn chính thức (`get.docker.com`), rồi `sudo usermod -aG docker namdo`.
Tailscale: cài theo hướng dẫn chính thức, rồi `sudo tailscale up --hostname=homeserver --accept-routes=false`. **Không** bật exit node
(exit node duy nhất là Pi VN). Kiểm bằng `tailscale debug prefs`. Trên trang Tailscale, **xoá node `homeserver` cũ**.
Node mới có thể nhận IP Tailscale mới. Nếu vậy, sửa `HostName` trong `/root/.ssh/config` ở bước 4.11.

### 4.3 Gắn ổ backup USB
Cắm ổ 3TB, rồi:
```bash
sudo mkdir -p /srv/backup && echo 'UUID=bdc27aff-78e9-401c-b891-935e8c96ccc2 /srv/backup ext4 defaults,nofail 0 2' | sudo tee -a /etc/fstab && sudo mount /srv/backup && ls /srv/backup/restic
```
Nếu ổ USB cũng hỏng, dùng kho trên Mac: làm bước 4.11 trước, rồi thay `-r /srv/backup/restic` bằng `-r sftp:mac-m2:/Volumes/Backup/restic` ở các bước sau.
Nhớ mount ổ trên Mac trước (`diskutil mount <Volume UUID>`).

### 4.4 Đặt mật khẩu restic, xem snapshot
```bash
sudo install -d -m 711 /etc/homelab && read -rsp "Mật khẩu restic: " p && echo && printf '%s' "$p" | sudo tee /etc/homelab/restic.pass >/dev/null && unset p && sudo chmod 600 /etc/homelab/restic.pass
sudo restic -r /srv/backup/restic --password-file /etc/homelab/restic.pass snapshots --latest 3
```
Thấy danh sách snapshot là mật khẩu đúng. Ghi lại ID snapshot mới nhất có đường dẫn `/home/namdo`.

### 4.5 Khôi phục ra thư mục tạm (không ghi đè hệ thống mới)
```bash
sudo restic -r /srv/backup/restic --password-file /etc/homelab/restic.pass restore latest --target /var/tmp/restore --include /etc --include /home/namdo --include /srv/fast/dumps
```
Khoảng 20 GiB, mất 10–20 phút từ ổ USB. Kho Mac qua mạng thì lâu hơn.

### 4.6 Chép lại cấu hình hệ thống, chọn lọc
**Không** chép đè cả `/etc`, vì hệ thống mới có file riêng của nó. Chỉ chép những mục sau, rồi so sánh từng mục:
```bash
R=/var/tmp/restore
sudo cp -a $R/etc/homelab/. /etc/homelab/
sudo cp -a $R/etc/ssh/sshd_config.d/10-hardening.conf /etc/ssh/sshd_config.d/ && sudo sshd -t && sudo systemctl reload ssh
sudo cp -a $R/etc/sudoers.d/homelab-hermes $R/etc/sudoers.d/namdo-hwdiag /etc/sudoers.d/ && sudo visudo -c
sudo cp -a $R/etc/nut/. /etc/nut/
grep -E 'nfs|/srv/' $R/etc/fstab
```
Thêm vào `/etc/fstab` các dòng `/srv/nas` (NFS) và `/mnt/nas-data` (automount) từ dòng `grep` cuối. Dòng `/srv/backup` đã thêm ở 4.3, đừng thêm trùng.

### 4.7 Chép lại thư mục nhà và crontab
```bash
sudo rsync -aHAX --numeric-ids /var/tmp/restore/home/namdo/ /home/namdo/
crontab -u namdo /var/tmp/restore/srv/fast/dumps/host/crontab-namdo.txt   # chạy bằng namdo, không cần sudo
sudo install -d -m 700 /srv/fast/dumps && sudo cp -a /var/tmp/restore/srv/fast/dumps/. /srv/fast/dumps/
```
Các thư mục bị loại khỏi backup (venv, `node_modules`, `.cache`, thumbnail Immich) sẽ **không có**. Chúng được tạo lại ở các bước sau.

### 4.8 Mount NAS
```bash
sudo mkdir -p /srv/nas && sudo mount /srv/nas && ls -la /srv/nas/.nas-homelab-sentinel && df -h /srv/nas
```
Mount treo thì kiểm NFS trên UGOS: share `data`, quyền cho `192.168.0.88`, không ánh xạ root (`no_root_squash`).

### 4.9 Cài script homelab và bật timer
```bash
sudo ~/projects/heomoi-homelab/homelab/install.sh
sudo systemctl enable --now homelab-backup-local.timer homelab-backup-mac.timer homelab-monitor-storage.timer homelab-nas-health.timer homelab-maintain.timer homelab-restore-drill.timer homelab-ups-fsd.path
```
**Chỉ bật timer backup sau khi 4.10 xong**, để snapshot đầu tiên của máy mới có đủ dịch vụ.

### 4.10 Dựng lại các dịch vụ Docker
Danh sách những gì đã chạy nằm ở `/srv/fast/dumps/host/docker-ps.txt`. Còn mount, image và cổng của từng container nằm ở `docker-inspect.json`.
Thứ tự:

1. **Immich**: database khôi phục **từ dump**. Đừng dùng thư mục Postgres chép thô, vì nó được chép lúc DB đang chạy nên có thể hỏng.
   - Đổi tên thư mục dữ liệu Postgres cũ đi, rồi chỉ chạy `immich_postgres` với thư mục trống.
   - `gunzip -c /srv/fast/dumps/immich_postgres-<mới nhất>.sql.gz | docker exec -i immich_postgres psql -U postgres -d postgres`
   - Chạy cả stack, đăng nhập web, kiểm ảnh hiện ra.
   - Vào **Administration → Jobs → Generate Thumbnails → Missing**. Việc này chạy nền vài giờ.
2. **knowledge_db**: làm tương tự với dump `knowledge_db-<mới nhất>.sql.gz` (user `knowledge`).
3. **Home Assistant** (`/config` = `~/home-devices/ha`): dùng bản backup HA mới nhất trong `~/home-devices/ha/backups`. Tính năng Restore của HA đáng tin hơn thư mục cấu hình chép thô.
   HomeKit có thể phải ghép đôi lại.
4. **Các stack còn lại** (Homepage, go2rtc, audiobookshelf, calibre-web, ha-fusion, Syncthing, Dozzle, Beszel…): vào từng thư mục compose trong
   `~/projects/` và `~/home-devices/compose/`, chạy `docker compose up -d`.
5. **Pi-hole**: xem trong `docker-ps.txt` Pi-hole chạy bằng Docker hay cài thẳng trên host. Nếu bằng Docker, chạy lại stack của nó.
   Nếu trên host, cài lại Pi-hole, rồi chép `/var/tmp/restore/etc/pihole/` vào `/etc/pihole/`. Kiểm `dig @192.168.0.88 google.com`.
6. **Hermes**: `~/.hermes` đã có lại. Riêng `hermes-agent/venv` và `node_modules` phải cài lại theo hướng dẫn của hermes-agent.
   `state.db` lấy từ `/srv/fast/dumps/host/hermes-state.db.bak`, vì bản "sống" không được backup.

### 4.11 Cấp lại quyền SSH cho root (backup sang Mac, kiểm NAS)
`/root` chưa được backup, nên tạo key mới. Làm giống GĐ5 bước 5.5 và 5.6:
```bash
sudo ssh-keygen -t ed25519 -N '' -f /root/.ssh/id_ed25519 && sudo cat /root/.ssh/id_ed25519.pub
```
- **Mac**: thêm dòng `from="<IP Tailscale mới>,192.168.0.88" <public key>` vào `~/.ssh/authorized_keys` của `namdo`. Xoá dòng key root cũ.
- **NAS**: thêm `from="192.168.0.88" <public key>` vào `~/.ssh/authorized_keys` của `namdo` trên NAS. Xoá dòng cũ.
  File sudoers `homelab-smart` vẫn nằm trên NAS, không phải làm lại.
- Tạo `/root/.ssh/config` có alias `mac-m2` (`HostName` = IP Tailscale của Mac, `User namdo`). Rồi chạy `sudo ssh mac-m2 true` và
  so fingerprint với fingerprint thật trên Mac (`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`).

### 4.11b Giám sát
- Healthchecks: link ping nằm trong `/etc/homelab/secrets.env` đã khôi phục. **Giữ nguyên tên check** trên healthchecks.io, không tạo check mới,
  để không tách lịch sử.
- Kuma chạy trên Pi VN, không cần khôi phục. Chỉ kiểm các monitor xanh lại.
- Hermes: kiểm `hermes --version`, gửi 1 tin Telegram, chạy tay 1 job cron. `crontab -l` phải có đủ dòng như `crontab-namdo.txt`.

### 4.12 Kiểm trước khi coi là xong
| Kiểm | Lệnh / cách | Đạt khi |
|---|---|---|
| NAS | `findmnt /srv/nas` | là NFS, có sentinel |
| Container | `docker ps --format '{{.Names}}' \| sort` so với `docker-ps.txt` | đủ, trừ các dịch vụ đã cố ý dừng |
| Immich | mở web, xem ảnh cũ và mới | ảnh hiện, tìm kiếm chạy |
| Home Assistant, camera | mở HA, xem 1 camera qua go2rtc | có hình, điều khiển được |
| DNS | `dig @192.168.0.88 google.com` | có trả lời |
| UPS | `upsc ups0@localhost ups.status` | `OL` |
| Backup | `sudo systemctl start homelab-backup-local.service` rồi xem journal | snapshot mới, không lỗi |
| Backup Mac | `sudo systemctl start homelab-backup-mac.service` | snapshot mới, ổ tự gỡ |
| Healthchecks | trang healthchecks.io | các check xanh |
| NAS health | `sudo /opt/homelab/bin/monitor.sh nas-health` | `exit=0` |

Xong thì xoá `/var/tmp/restore`, và ghi lại sự cố vào `home-devices/EXECUTION-LOG.md`.

---

## 5. Tình huống B — NAS hỏng

**Trước hết, đừng vội format hay khởi tạo gì trên ổ.**
- **Máy NAS hỏng nhưng ổ còn tốt**: 2 ổ là RAID1 (mdadm) + Btrfs. Chỉ cần **một ổ** là đọc được trên máy Linux (`mdadm --assemble --run`, rồi
  `mount -o ro`), hoặc lắp vào NAS UGREEN mới cùng dòng. Chép dữ liệu ra trước, rồi mới tính bước khác.
- **Cả 2 ổ hỏng**: dữ liệu gốc mất, khôi phục từ restic:
  1. NAS mới: tạo share `data`, thư mục `homelab`. Bật NFS cho `192.168.0.88`: `rw`, `sync`, không ánh xạ root.
  2. Trên server: `sudo mount /srv/nas`, tạo lại file sentinel (xem `setup-nfs.sh apply`).
  3. Dừng các container dùng `/srv/nas` (Immich, audiobookshelf, calibre-web…).
  4. Khôi phục từ **ổ USB** (nhanh nhất vì cắm thẳng vào server):
     `sudo restic -r /srv/backup/restic --password-file /etc/homelab/restic.pass restore latest --target / --include /srv/nas`
     Khoảng 806 GiB qua NFS, ước **3–5 giờ**. Ổ USB hỏng thì dùng kho Mac, lâu hơn nhiều: lần backup đầu lên Mac mất khoảng 10 giờ.
  5. Chạy lại container, kiểm Immich.
  6. **Tắt timer backup cho tới khi khôi phục xong**. Nếu không, lần backup lúc NAS còn trống sẽ tạo ra snapshot rỗng. Sentinel
     chặn được trường hợp này, nhưng không nên dựa vào nó.

## 6. Tình huống C — mất cả nhà

Hiện tại **mọi bản sao đều ở trong nhà**: NAS, ổ USB, Mac mini. Nếu Mac mini còn (ví dụ mang theo được), làm theo mục 5 với kho Mac.
Nếu không còn gì: **chưa có cách khôi phục**. Đây là lý do của **GĐ12** (backup ngoài nhà, Backblaze B2 hoặc ổ gửi nhà người thân).

---

## 7. Việc nên làm để runbook này chạy tốt hơn

| Việc | Vì sao | Thuộc |
|---|---|---|
| ✅ Thêm `/root` vào `BACKUP_PATHS` (1/1/2027) | giữ được key, `/root/.ssh/config` và known_hosts: ở 4.11 chép lại từ bản khôi phục, chỉ tạo key mới nếu muốn | đã làm |
| Diễn tập mục 4.4–4.5 mỗi quý | chứng minh mật khẩu restic ngoài server là đúng, và khôi phục được `/etc/homelab` + `/home/namdo` | GĐ7 |
| Backup ngoài nhà | tình huống C | GĐ12 |
| Thử mất điện thật | biết chắc hệ thống tự lên lại sau sự cố điện | GĐ8.1 |
