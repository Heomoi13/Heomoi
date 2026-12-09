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

# Đợi NFS sẵn sàng (Immich, Samba… cần /srv/nas), tối đa 5 phút như fstab
for _ in $(seq 1 30); do
  is_nfs_mount "${PRIMARY:-/srv/nas}" && break
  sleep 10
done
is_nfs_mount "${PRIMARY:-/srv/nas}" || log "Cảnh báo: ${PRIMARY:-/srv/nas} chưa phải NFS sau 5 phút — vẫn bật container"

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
