# GĐ8.1 — Thử mất điện thật (cổng 2b, lần 2)

Soạn 01/01/2027. Lần thử đầu (08/12/2026) phát hiện 2 lỗi, đã sửa:
- server không tự bật lại: BIOS đang là *Last State*, đã đổi sang *Power On*;
- 20/24 container không tự lên: đã thêm `homelab-ups-restore.service`.

Lần này kiểm **cả chuỗi sau khi sửa**, cộng những thứ thêm vào từ đó tới nay: ổ backup USB, timer restic, kiểm NAS hằng ngày.

Quy ước: 👤 chủ nhà làm, 🤖 Hermes làm (chỉ đọc), ⛔ cổng chờ chủ nhà xác nhận.

---

## 1. Chọn giờ

- Buổi tối, khoảng **19:00–22:00**. Tránh các khung:
  - 02:30–05:00 (backup local);
  - 04:00–05:00 (backup Mac);
  - Chủ nhật 06:00 (bảo trì restic);
  - 08:10 (kiểm NAS).
- Báo cả nhà: **khoảng 15 phút** không có Wi-Fi, Immich, camera hay nhà thông minh. Deco chính cắm vào UPS, nên cũng tắt theo.
- Cần khoảng **30 phút** của bạn, cả phần kiểm sau đó.

## 2. Chuẩn bị (trước hôm thử)

### 2.1 👤 Kiểm phần cứng
| Kiểm | Vì sao |
|---|---|
| **Ổ backup USB 3TB** cắm nguồn vào đâu? Phải là ổ **"Battery"** của UPS, hoặc ổ tường. **Không được** là ổ "Surge only" của UPS | Ổ "Surge only" mất điện **ngay** khi rút UPS, lúc ổ còn đang mount. Lần rút cáp ngày 24/12 đã phải chạy `e2fsck` |
| Modem/hộp NBN cắm vào đâu | Cắm ổ tường thì Internet vẫn còn qua Wi-Fi tới khi Deco tắt, nên tin Telegram vẫn tới. Nếu Deco cũng đã tắt thì xem tin qua 4G |
| Mac mini cắm vào đâu? | Lần thử 31/12, Mac **đã khởi động lại lúc 23:28**, tức là cũng mất điện. Chấp nhận được (Mac chỉ giữ bản backup thứ 3), nhưng macOS tự mount ổ USB Backup khi khởi động. Từ commit `6f9bef4`, backup Mac tự tháo ổ khi xong. Mac phải bật tuỳ chọn tự khởi động sau mất điện: `ssh mac-m2 'pmset -g \| grep autorestart'` ra `1` |

### 2.2 🤖 Kiểm phần mềm (chỉ đọc), gửi Hermes
```text
Chỉ đọc — chuẩn bị GĐ8.1 (thử mất điện thật). Không sửa gì.
1. sudo /opt/homelab/bin/homelab-ops.sh ups-status → battery.charge (cần 100), battery.runtime (cần ≥ 1200 s), ups.load, ups.status (OL).
2. sudo /opt/homelab/bin/homelab-ops.sh ups-dry-run → in đủ bước 1–5.
3. systemctl is-enabled homelab-ups-restore.service; systemctl is-active homelab-ups-fsd.path nut-monitor nut-server; upsc ups0@localhost ups.status (OL).
4. findmnt /srv/nas /srv/backup; docker ps --format '{{.Names}}' | wc -l (ghi số container đang chạy làm mốc); ls /run/homelab-maintenance (không được có).
5. systemctl list-timers 'homelab-*' --no-pager → không timer backup/maintain/nas-health/restore-drill nào chạy trong 60 phút tới (monitor-storage chạy hằng giờ, không tính: nó chỉ đọc).
Báo bảng gọn.
```

### 2.3 👤 Kiểm BIOS và tin Telegram của UPS (trên homeserver)
```bash
d=/sys/class/firmware-attributes/thinklmi/attributes; sudo cat "$d/After Power Loss/current_value" "$d/pending_reboot"; sudo -u nut /opt/homelab/bin/nut-upssched-cmd.sh notify_online
```
Kết quả đúng:
- dòng 1 là `Power On`, dòng 2 là `0`;
- điện thoại nhận tin "✅ Có điện lại" từ bot cảnh báo.

### 2.4 👤 Kiểm NAS
Vào UGOS → **Control Panel → Hardware & Power → UPS**:
- **Network UPS slave**, host `192.168.0.88`, port `3493`;
- **Auto shutdown**, chờ **5 phút**;
- bấm **Check connection**, phải ra thành công.

Mục **Auto power-on khi có điện** phải đang bật.

⛔ **Chỉ thử khi 2.1–2.4 đều đạt.**

## 3. Thử — diễn biến từng phút

👤 Mở sẵn trên điện thoại: Telegram, đồng hồ bấm giờ. Mở thêm giấy hoặc Notes để ghi giờ thật của từng sự kiện.

**Bắt đầu: rút phích UPS khỏi ổ tường. Không tắt công tắc UPS.**

| Mốc (ước) | Phải thấy | Nếu không thấy |
|---|---|---|
| 0:00 | Telegram "⚡ Mất điện". UPS kêu bíp | Chưa có tin sau 1 phút: **cắm điện lại**, dừng thử. NUT không thấy mất điện |
| 3:00 | Telegram "🔌 Mất điện quá 3 phút — tắt có thứ tự…" | Chưa có tin sau 4:00: **cắm điện lại**. Bộ đếm sẽ tự huỷ, không có gì tắt. Gửi Hermes xem `logs ups-fsd` |
| 3:00–5:30 | Container dừng, NFS gỡ. Immich, HA, camera mất kết nối | — |
| ~5:00 | NAS bắt đầu tắt (đèn nháy, quạt chậm dần) | Quá 6:00 NAS vẫn chạy: **cứ để yên**. Sau 7 phút chờ (420 s), server vẫn tắt, và có Telegram "⚠️ NAS chưa tắt". Ghi lại để sửa cài đặt UGOS |
| ~6:00–7:00 | NAS tắt hẳn | — |
| ~7:00–8:00 | Server tắt (đèn nguồn tắt) | — |
| ~8:00–18:00 | **Deco và hộp quang vẫn chạy**, Wi-Fi và Internet còn (UPS giữ điện 2 giờ sau khi server tắt) | Deco tắt ngay sau server: ghi lại. `offdelay` mới chưa có hiệu lực |
| ~18:00 | **Cắm phích UPS lại vào tường.** Không chờ hết 2 giờ: lần này kiểm **chốt huỷ lệnh cắt** | — |
| ngay sau đó | **Bấm nút nguồn server và NAS** (UPS chưa cắt nên chúng không tự bật) | — |
| +2:00–4:00 | Telegram "🔁 … đã huỷ lệnh cắt (shutdown.stop)" | Không có tin sau 5 phút: chạy `upsc ups@localhost ups.timer.shutdown` trên server. Ra số dương thì **tắt có thứ tự server trước khi hết giờ**, rồi gửi mình |
| +5:00–8:00 | Telegram báo đã bật lại container (`ups-restore`) | Không có tin sau 10 phút: gửi Hermes mục 4 |

**Huỷ giữa chừng:** cắm lại điện **trước mốc 3:00** thì không có gì tắt. Sau mốc 3:00 mà NAS vẫn chạy thì script **tự khởi động lại server** để khôi phục mọi thứ. Không cần làm gì thêm.

## 4. Kiểm sau khi bật lại

🤖 Gửi Hermes, khoảng 10 phút sau khi có Wi-Fi:
```text
Chỉ đọc — kiểm sau GĐ8.1 (thử mất điện).
1. Dòng thời gian: sudo /opt/homelab/bin/homelab-ops.sh logs ups-fsd và logs ups-restore → giờ từng bước (cờ bảo trì, dừng container, gỡ NFS, NAS tắt sau bao nhiêu giây, FSD); last -x | head (giờ tắt và bật server); uptime.
2. findmnt /srv/nas /srv/backup (ổ backup USB PHẢI mount lại — fstab nofail có thể im lặng bỏ qua); ls /srv/nas/.nas-homelab-sentinel.
3. docker ps số container so với mốc trước thử; container nào có trong /var/lib/homelab/ups-stopped-containers.done-* mà không chạy → liệt kê. ls /run/homelab-maintenance (không được còn).
4. Immich (curl -s localhost:2283/api/server/ping), HA (:8123), go2rtc (1 camera có hình), Pi-hole (dig @127.0.0.1 google.com).
5. upsc ups@localhost ups.status = OL, battery.charge đang sạc lại.
6. systemctl list-timers 'homelab-*' --no-pager (đủ 6 timer); systemctl --failed.
7. Healthchecks + Kuma: check nào đỏ, có tự xanh lại không.
Ghi dòng thời gian thật + kết quả vào home-devices/EXECUTION-LOG.md, commit "GĐ8.1 thử mất điện". Không sửa gì khác; lỗi thì báo, đề xuất cách sửa.
```

👤 Tự xem thêm:
- trên homeserver: `sudo /opt/homelab/bin/monitor.sh nas-health; echo "exit=$?"`. Đúng là `exit=0` (RAID `[UU]`, SMART không tăng);
- Immich trên điện thoại: ảnh hiện bình thường;
- Apple Home: đèn và ổ cắm điều khiển được;
- 1 camera có hình.
- Mac: `ssh mac-m2 'sysctl -n kern.boottime; mount | grep -c /Volumes/Backup'`. Nếu Mac vừa khởi động lại thì ổ Backup có thể đang mount (`1`). Sáng hôm sau, sau backup 04:00, số này phải về `0`.

## 5. Đạt khi

- [ ] Telegram báo đúng 3 tin: mất điện, tắt có thứ tự, đã bật lại container.
- [ ] Container dừng **trước** khi NAS tắt, và NAS tắt **trước** server.
- [ ] Deco và Internet **chạy suốt** sau khi server tắt; bật server sớm thì lệnh cắt của UPS **được huỷ** (tin 🔁).
- [ ] (Đã đạt 08/12 và 31/12) Khi UPS cắt rồi có điện, server và NAS **tự bật**.
- [ ] Đủ container như trước khi thử, `/srv/nas` và `/srv/backup` đều đã mount.
- [ ] RAID `[UU]`, SMART không tăng, đêm đó backup restic chạy bình thường.
- [ ] Sáng hôm sau: cả backup local và Mac đều đạt (báo cáo 07:30 im lặng), ổ Backup trên Mac đã được tháo.

Đạt hết thì GĐ8 xong. Hỏng bước nào thì sửa, rồi thử lại vào một tối khác.
