#!/usr/bin/env bash
# Cổng sudo duy nhất cho Hermes. Chỉ chạy được các lệnh cố định bên dưới, không nhận tham số tự do.
# sudoers:  namdo ALL=(root) NOPASSWD: /opt/homelab/bin/homelab-ops.sh
#
# Nguyên tắc:
#  - Lệnh chỉ đọc / kiểm tra: có ở đây.
#  - Lệnh bật timer: có, nhưng chỉ những timer có tên cố định.
#  - Lệnh thay đổi lớn (cutover switch/rollback, format ổ, restic init, install.sh): KHÔNG có ở đây.
#    Chủ nhà tự chạy sau khi duyệt, vì đó là ranh giới kiểm soát của người.
# sudo xoá biến môi trường, nên CONFIRM=YES hay HOMELAB_ETC không lọt qua được.

. "$(dirname "$(readlink -f "$0")")/lib.sh"
require_root
load_config

BIN=$(dirname "$(readlink -f "$0")")
cmd=${1:-help}
arg=${2:-}

seed_status() {
  echo "== homelab-seed.service"
  systemctl show homelab-seed.service -p ActiveState -p SubState \
    -p ExecMainStartTimestamp -p ExecMainExitTimestamp -p ExecMainStatus
  echo "== seed.last_ok: $(cat "$HOMELAB_STATE/seed.last_ok" 2>/dev/null || echo chưa)"
  echo "== timer: $(systemctl is-enabled homelab-seed.timer 2>/dev/null)"
  echo "== dumps trên NAS:"
  ls -l "$NAS_MOUNT/$NAS_META_SUBDIR/dumps" 2>&1 | tail -6
  echo "== dung lượng NAS:"
  df -h "$NAS_MOUNT" | tail -1
}

seed_verify() {
  local n
  n=$(rsync -aHn --numeric-ids -i --exclude-from="$HOMELAB_ETC/excludes.txt" \
    "$PRIMARY/" "$NAS_MOUNT/$NAS_HOMELAB_SUBDIR/" | grep -v '^\.d\.\.t' | grep -c .)
  echo "Số mục khác nhau giữa $PRIMARY và NAS: $n"
}

# GĐ5 — kiểm tra trước cổng 5a. Chỉ đọc, không in giá trị bí mật (secrets.env chỉ báo có/trống).
gd5_precheck() {
  local v dev disk age
  echo "== 1. Cấu hình (homelab.env)"
  for v in OLD_HDD_PART OLD_HDD_MOUNT BACKUP_MOUNT RESTIC_REPO_LOCAL RESTIC_PASSWORD_FILE BACKUP_PATHS BACKUP_EXCLUDE_PATHS RESTIC_KEEP; do
    printf '  %-22s %s\n' "$v" "${!v:-<trống>}"
  done
  echo "== 2. Biến bí mật (secrets.env) — chỉ báo có/trống"
  for v in TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID HC_BACKUP_LOCAL HC_BACKUP_MAC HC_MAINTAIN HC_MONITOR; do
    if [[ -n ${!v:-} ]]; then printf '  %-20s có\n' "$v"; else printf '  %-20s TRỐNG\n' "$v"; fi
  done
  echo "== 3. Ổ HDD cũ"
  if [[ -n ${OLD_HDD_PART:-} && $OLD_HDD_PART != *CHANGE_ME* && -b $OLD_HDD_PART ]]; then
    dev=$(readlink -f "$OLD_HDD_PART"); disk=/dev/$(lsblk -no PKNAME "$dev")
    echo "  partition: $dev   ổ: $disk   đúng model ST3000DM003: $([[ $OLD_HDD_PART == *ST3000DM003* ]] && echo có || echo KHÔNG)"
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$disk" | sed 's/^/  /'
    findmnt -S "$dev" -o TARGET,OPTIONS -n | sed 's/^/  đang mount: /'
    df -h "$dev" 2>/dev/null | tail -1 | sed 's/^/  /'
    echo "  thư mục cấp 1 (tên + dung lượng):"
    if findmnt -S "$dev" >/dev/null; then
      du -sh "$(findmnt -n -o TARGET -S "$dev")"/* 2>/dev/null | sed 's/^/    /'
    fi
    echo "  SMART:"
    if command -v smartctl >/dev/null; then
      smartctl -H "$disk" | grep -iE 'overall|result' | sed 's/^/    /'
      smartctl -A "$disk" | awk '$1 ~ /^(5|9|187|188|197|198|199)$/ {printf "    %-3s %-24s raw=%s\n", $1, $2, $10}'
    else
      echo "    (chưa cài smartmontools)"
    fi
  else
    echo "  OLD_HDD_PART chưa đặt hoặc không tồn tại: ${OLD_HDD_PART:-<trống>}"
  fi
  echo "== 4. Dữ liệu gốc đã ở NAS + tuổi cutover"
  primary_on_nas && echo "  $PRIMARY là NFS và có sentinel: có" || echo "  $PRIMARY: KHÔNG đạt (không format được)"
  if [[ -f $HOMELAB_STATE/cutover.state ]]; then
    age=$((($(date +%s) - $(date -d "$(cat "$HOMELAB_STATE/cutover.state")" +%s)) / 86400))
    echo "  cutover lúc $(cat "$HOMELAB_STATE/cutover.state") — $age ngày (cần ≥ 14)"
  else
    echo "  không có $HOMELAB_STATE/cutover.state"
  fi
  echo "== 5. Công cụ và kho"
  echo "  restic: $(command -v restic >/dev/null && restic version | head -1 || echo CHƯA CÀI)"
  [[ -s ${RESTIC_PASSWORD_FILE:-/nonexistent} ]] && echo "  file mật khẩu restic: đã có ($(stat -c '%a %U' "$RESTIC_PASSWORD_FILE"))" || echo "  file mật khẩu restic: chưa có (restic-init sẽ tạo)"
  mountpoint -q "${BACKUP_MOUNT:-/srv/backup}" && echo "  ${BACKUP_MOUNT} đã mount (?? — chưa format mà đã có)" || echo "  ${BACKUP_MOUNT:-/srv/backup}: chưa mount (đúng, trước 5a)"
  echo "  dung lượng cần backup:"
  for v in $BACKUP_PATHS; do df -h "$v" 2>/dev/null | tail -1 | awk -v p="$v" '{print "    " p ": đã dùng " $3 " (cả ổ/share)"}'; done
  echo "== 6. Timer homelab"
  systemctl list-timers 'homelab-*' --all --no-pager | sed 's/^/  /'
  echo "== 7. Script đã cài (sha256 rút gọn — so với repo)"
  (cd "$BIN" && sha256sum ./*.sh | awk '{print "  " substr($1,1,12) "  " $2}')
}

case $cmd in
  gd5-precheck) gd5_precheck ;;
  seed-status) seed_status ;;
  seed-verify) seed_verify ;;
  enable-seed-timer) systemctl enable --now homelab-seed.timer && systemctl list-timers homelab-seed.timer --no-pager ;;
  discover) "$BIN/00-discover.sh" ;;
  nfs-test) "$BIN/setup-nfs.sh" test ;;
  cutover-status) "$BIN/cutover.sh" status ;;
  cutover-preflight) "$BIN/cutover.sh" preflight ;;
  nas-precheck)
    case $arg in before|rebuild|after) "$BIN/nas-precheck.sh" "$arg" ;; *) die "nas-precheck before|rebuild|after" ;; esac ;;
  monitor)
    case $arg in storage|nas-health) "$BIN/monitor.sh" "$arg" ;; *) die "monitor storage|nas-health" ;; esac ;;
  ups-status) upsc ups@localhost 2>&1 | grep -E 'battery\.(charge|runtime)|ups\.(status|load)' ;;
  ups-dry-run) "$BIN/nut-shutdown.sh" fsd --dry-run ;;
  logs)
    case $arg in seed|backup-local|backup-mac|maintain|monitor-storage|nas-health|restore-drill|ups-fsd|ups-restore)
      journalctl -u "homelab-$arg.service" -n 80 --no-pager ;;
    *) die "logs seed|backup-local|backup-mac|maintain|monitor-storage|nas-health|restore-drill|ups-fsd|ups-restore" ;; esac ;;
  timers) systemctl list-timers 'homelab-*' --all --no-pager ;;
  container)
    # GĐ11.8: Hermes không còn socket Docker trực tiếp → start/stop/restart đi qua đây.
    # Chỉ container có tên trong OPS_CONTAINERS (homelab.env). Không run/create/rm/exec/pull.
    name=${3:-}
    case $arg in start|stop|restart) ;; *) die "container start|stop|restart <tên>" ;; esac
    [[ $name =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || die "Tên container không hợp lệ."
    [[ " ${OPS_CONTAINERS:-} " == *" $name "* ]] || die "Container '$name' không có trong OPS_CONTAINERS."
    [[ -e /run/homelab-maintenance ]] && die "Đang bảo trì (/run/homelab-maintenance) — không đụng container."
    logger -t homelab-ops "container $arg $name (bởi ${SUDO_USER:-?})"
    docker "$arg" "$name" >/dev/null && docker ps -a --filter "name=^${name}\$" --format '{{.Names}}\t{{.Status}}' ;;
  ports)
    # Chỉ đọc. Không in biến môi trường hay cấu hình của dịch vụ.
    echo "== Cổng đang nghe: giao thức | địa chỉ:cổng | tiến trình"
    ss -tulpnH | awk '{print $1, $5, $7}' | sed -E 's/users:\(\("([^"]+)".*/\1/' | sort -k2 -u
    echo "== Container publish cổng ra host"
    docker ps --format '{{.Names}}\t{{.Ports}}' | awk -F'\t' '$2 ~ /->/'
    echo "== Container network_mode host (mọi cổng của nó nằm thẳng trên host)"
    docker ps -q | xargs -r docker inspect -f '{{.Name}} {{.HostConfig.NetworkMode}}' | awk '$2=="host"{print substr($1,2)}'
    echo "== UFW"
    ufw status verbose 2>/dev/null || echo "(không có ufw)"
    echo "== iptables DOCKER-USER (cổng Docker publish đi vòng qua UFW)"
    iptables -S DOCKER-USER 2>/dev/null || echo "(không có chain DOCKER-USER)"
    ;;
  *)
    cat <<'EOF'
Dùng: sudo /opt/homelab/bin/homelab-ops.sh <lệnh>
  seed-status | seed-verify | enable-seed-timer
  discover | nfs-test
  cutover-status | cutover-preflight
  nas-precheck before|rebuild|after
  monitor storage|nas-health
  ups-status | ups-dry-run
  logs <seed|backup-local|backup-mac|maintain|monitor-storage|nas-health|restore-drill|ups-fsd|ups-restore>
  timers | ports | gd5-precheck
  container start|stop|restart <tên>   (chỉ tên trong OPS_CONTAINERS)
EOF
    ;;
esac
