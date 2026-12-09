#!/usr/bin/env bash
# GIAI ĐOẠN 2 — Tắt máy có thứ tự khi mất điện (UPS CyberPower VP1600ELCD qua USB, NUT primary trên server).
#
# Luồng chuẩn (mất điện kéo dài):
#   ONBATT → upssched đếm 180 s → nut-upssched-cmd.sh (user nut) tạo /run/nut/homelab-fsd-request
#   → systemd homelab-ups-fsd.path → homelab-ups-fsd.service (root) chạy:  nut-shutdown.sh fsd
#        1. cờ bảo trì /run/homelab-maintenance (job giám sát không tự bật lại container)
#        2. dừng mọi container (Immich, Home Assistant, go2rtc, ...)
#        3. gỡ NFS /srv/nas và /mnt/nas-data  → không còn gì ghi lên NAS
#        4. chờ NAS tự tắt (UGOS: Network UPS slave, đọc "ups0", tự tắt sau 5 phút chạy pin)
#        5. upsmon -c fsd
#   → upsmon chạy SHUTDOWNCMD:  nut-shutdown.sh final  → server tắt
#   → driver ra lệnh UPS cắt điện ổ cắm sau 60 s; có điện lưới lại → bật lại → server + NAS tự khởi động.
# Luồng dự phòng (pin yếu trước khi hết 180 s): upsmon tự FSD → "final" tự làm bước 1–3 nếu chưa làm.
#
# Lệnh: nut-shutdown.sh fsd|final [--dry-run]     (--dry-run: chỉ in các bước, không làm gì)

. "$(dirname "$(readlink -f "$0")")/lib.sh"
load_config optional

MODE=final DRY=0
for a in "$@"; do
  case $a in
    fsd|final) MODE=$a ;;
    --dry-run) DRY=1 ;;
    *) die "Dùng: $0 fsd|final [--dry-run]" ;;
  esac
done
((DRY)) || require_root

PRIMARY=${PRIMARY:-/srv/nas}
NAS_MOUNT=${NAS_MOUNT:-/mnt/nas-data}
PREPARED=/run/homelab-ups-prepared
RESTORE_LIST=${HOMELAB_STATE:-/var/lib/homelab}/ups-stopped-containers

do_() { if ((DRY)); then log "[dry-run] $*"; else "$@"; fi; }

prepare() {
  if [[ -f $PREPARED ]] && ((!DRY)); then
    log "Container và NFS đã được xử lý trước đó — bỏ qua."
    return 0
  fi
  log "Bước 1: đặt cờ bảo trì"
  ((DRY)) || echo "mất điện (UPS) từ $(date '+%F %T')" >/run/homelab-maintenance

  local ids names
  ids=$(docker ps -q 2>/dev/null)
  names=$(docker ps --format '{{.Names}}' 2>/dev/null)
  log "Bước 2: dừng $(wc -w <<<"$ids") container (ghi danh sách để bật lại sau khi khởi động)"
  # docker stop đánh dấu container là "do người dừng" → unless-stopped không tự lên sau reboot.
  # Ghi danh sách vào ổ (không phải /run) để homelab-ups-restore.service bật lại đúng những container này.
  if ((!DRY)) && [[ -n $names ]]; then
    mkdir -p "$HOMELAB_STATE"
    printf '%s\n' "$names" >"$RESTORE_LIST"
    chmod 600 "$RESTORE_LIST"
  fi
  # shellcheck disable=SC2086
  [[ -n $ids ]] && do_ timeout 150 docker stop -t 60 $ids >/dev/null

  log "Bước 3: dừng dịch vụ host giữ NFS (${CUTOVER_STOP_SERVICES:-không có}), gỡ NFS"
  local s
  for s in ${CUTOVER_STOP_SERVICES:-}; do
    do_ timeout 30 systemctl stop "$s"
  done
  do_ sync
  local m
  for m in "$PRIMARY" "$NAS_MOUNT"; do
    if timeout 10 mountpoint -q "$m" 2>/dev/null; then
      if ! do_ timeout 30 umount "$m"; then
        log "umount $m báo bận — tiến trình còn giữ:"
        fuser -vm "$m" 2>&1 | head -15 | while IFS= read -r l; do log "  $l"; done
        do_ umount -l "$m"
      fi
    fi
  done
  ((DRY)) || touch "$PREPARED"
}

# UGOS không đăng nhập NUT nên không nhận FSD: NAS tự tắt sau "Waiting time" trong UGOS (đặt 5 phút).
# Server phải còn chạy (upsd còn trả lời) cho tới khi NAS tắt hẳn, rồi mới tắt mình — nếu không,
# UPS cắt điện ổ cắm trong lúc NAS đang tắt dở.
#   - NAS không trả lời ping 3 lần liên tiếp → tiếp tục tắt server.
#   - Có điện lại trong lúc chờ và NAS vẫn chạy → huỷ tắt, KHỞI ĐỘNG LẠI server (khôi phục NFS + container).
#   - Quá NAS_WAIT_MAX giây (mặc định 420) → tiếp tục tắt server, báo Telegram.
wait_nas_down() {
  local ip=${NAS_IP:-192.168.1.123} max=${NAS_WAIT_MAX:-420} t=0 miss=0 ol=0
  log "Bước 4: chờ NAS ($ip) tự tắt — tối đa ${max}s"
  if ((DRY)); then
    log "[dry-run] ping $ip mỗi 10s; NAS mất 3 lần liên tiếp → bước 5; có điện lại mà NAS còn chạy → reboot server"
    return 0
  fi
  while ((t < max)); do
    if ping -c1 -W2 "$ip" >/dev/null 2>&1; then miss=0; else miss=$((miss + 1)); fi
    if ((miss >= 3)); then
      log "NAS đã tắt (sau ${t}s)"
      return 0
    fi
    if upsc ups@localhost ups.status 2>/dev/null | grep -qw OL; then ol=$((ol + 1)); else ol=0; fi
    if ((ol >= 6 && miss == 0)); then
      log "Có điện lại ≥60s và NAS vẫn chạy — huỷ tắt, khởi động lại server"
      tg_send "✅ Có điện lại trước khi NAS tắt — huỷ tắt máy, khởi động lại server để khôi phục NFS và container."
      rm -f "$PREPARED"
      /sbin/shutdown -r +0
      exit 0
    fi
    sleep 10
    t=$((t + 10))
  done
  log "Hết ${max}s mà NAS vẫn trả lời — tiếp tục tắt server"
  tg_send "⚠️ NAS chưa tắt sau ${max}s — server vẫn tắt; kiểm tra cài đặt UPS trong UGOS."
}

case $MODE in
  fsd)
    log "=== Mất điện kéo dài: tắt có thứ tự (dry-run=$DRY) ==="
    ((DRY)) || tg_send "🔌 Mất điện quá 3 phút — tắt có thứ tự: container → NFS → chờ NAS tắt → server."
    prepare
    wait_nas_down
    log "Bước 5: gửi FSD — server tắt, UPS cắt rồi bật lại ổ cắm"
    do_ "$(command -v upsmon || echo /usr/sbin/upsmon)" -c fsd
    ;;
  final)
    log "=== SHUTDOWNCMD: tắt server (dry-run=$DRY) ==="
    prepare
    do_ /sbin/shutdown -h +0
    ;;
esac
