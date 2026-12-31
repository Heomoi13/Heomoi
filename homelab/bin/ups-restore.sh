#!/usr/bin/env bash
# Sau khi server khởi động lại vì mất điện: bật lại đúng những container mà nut-shutdown.sh đã dừng.
# Chạy bởi homelab-ups-restore.service (After=docker.service, remote-fs.target).
# Không có danh sách → không làm gì (khởi động bình thường). Có cờ bảo trì → không bật, chỉ báo.
. "$(dirname "$(readlink -f "$0")")/lib.sh"
require_root
load_config optional

LIST=${HOMELAB_STATE:-/var/lib/homelab}/ups-stopped-containers
[[ -f $LIST ]] || exit 0

if [[ -f /run/homelab-maintenance ]]; then
  log "Có cờ bảo trì — không bật lại container, giữ danh sách $LIST"
  tg_send "⏸ Server lên lại sau mất điện nhưng đang có cờ bảo trì — chưa bật lại container (danh sách: $LIST)."
  exit 0
fi

# Đợi NFS sẵn sàng (Immich, Samba… cần /srv/nas). NAS có thể lên chậm hơn server: mount ở fstab đã bỏ cuộc,
# nên tự thử mount lại mỗi 20 s, tối đa 15 phút. Không được NFS → KHÔNG bật container (container chạy trên
# thư mục rỗng sẽ không thấy NAS kể cả khi mount sau, và có thể ghi nhầm vào SSD) — giữ danh sách, báo Telegram.
# (Thử mất điện 31/12/2026: NAS lên sau server, bản cũ chờ 5 phút rồi vẫn bật 18 container trên thư mục rỗng.)
P=${PRIMARY:-/srv/nas}
for i in $(seq 1 45); do
  is_nfs_mount "$P" && break
  timeout 60 mount "$P" 2>/dev/null && log "Đã mount $P (lần thử $i)"
  is_nfs_mount "$P" && break
  sleep 20
done
if ! is_nfs_mount "$P" || [[ ! -e $P/.nas-homelab-sentinel ]]; then
  log "LỖI: $P chưa phải NFS có sentinel sau 15 phút — không bật container, giữ danh sách $LIST"
  tg_send "⚠️ Server lên lại sau mất điện nhưng chưa mount được NAS sau 15 phút — CHƯA bật lại container. Kiểm NAS, rồi: sudo mount $P && sudo systemctl start homelab-ups-restore"
  exit 1
fi

ok=0 fail=0 failed=""
while IFS= read -r n; do
  [[ -n $n ]] || continue
  if docker start "$n" >/dev/null 2>&1; then
    ok=$((ok + 1))
  else
    fail=$((fail + 1)); failed+=" $n"
  fi
done <"$LIST"

log "Bật lại $ok container, lỗi $fail:${failed:- không}"
if ((fail)); then
  tg_send "⚠️ Sau mất điện: bật lại $ok container, LỖI $fail:$failed"
else
  tg_send "✅ Sau mất điện: đã bật lại đủ $ok container."
fi
mv "$LIST" "$LIST.done-$(date +%Y%m%d-%H%M%S)"
