#!/usr/bin/env bash
# GIAI ĐOẠN 5 — Backup bằng restic, có lịch sử phiên bản.
# Lệnh: restic-backup.sh local   — vào ổ HDD 3TB trên server (hằng đêm 02:30)
#       restic-backup.sh mac     — vào ổ USB "Backup" trên Mac M2 qua SFTP (hằng đêm 04:00)
# Ổ USB trên Mac chỉ được mount trong lúc backup: script tự mount bằng diskutil rồi gỡ ra.

. "$(dirname "$(readlink -f "$0")")/lib.sh"
require_root
load_config
require_vars PRIMARY BACKUP_PATHS RESTIC_PASSWORD_FILE RESTIC_KEEP

target=${1:-}
case $target in
  local) require_vars RESTIC_REPO_LOCAL BACKUP_MOUNT; repo=$RESTIC_REPO_LOCAL; hc=${HC_BACKUP_LOCAL:-} ;;
  mac) require_vars RESTIC_REPO_MAC MAC_M2_HOST MAC_M2_BACKUP_DIR; repo=$RESTIC_REPO_MAC; hc=${HC_BACKUP_MAC:-} ;;
  *) die "Dùng: $0 local|mac" ;;
esac

mac_check_space() {
  local line pct
  # df -Pk: cột 2 = tổng KB, cột 3 = đã dùng KB, cột 5 = %
  line=$(mac_ssh "df -Pk '$MAC_M2_BACKUP_DIR' | tail -1" 2>/dev/null)
  pct=$(awk '{print $5}' <<<"$line" | tr -dc 0-9)
  # Ghi số liệu vào log để dự báo dung lượng (GĐ11.6) — ổ Mac chỉ mount lúc backup
  [[ -n $pct ]] && log "Dung lượng ổ backup Mac: $(awk '{printf "%.1f/%.1f GiB", $3/1048576, $2/1048576}' <<<"$line") (${pct}%)"
  if [[ -n $pct ]] && ((pct >= DISK_WARN_PCT)); then
    alert mac-space "Ổ backup Mac M2 đã dùng ${pct}% (ngưỡng ${DISK_WARN_PCT}%)"
  elif [[ -n $pct ]]; then
    clear_alert mac-space "Ổ backup Mac M2 trở lại ${pct}%"
  fi
}

main() {
  take_lock backup "${BACKUP_LOCK_WAIT:-14400}"
  # Nguồn phải là NAS thật, không phải thư mục rỗng
  primary_on_nas || die "$PRIMARY không phải NFS có sentinel — không backup để tránh chụp thư mục rỗng."
  if [[ $target == local ]]; then
    mountpoint -q "$BACKUP_MOUNT" || die "$BACKUP_MOUNT chưa mount (ổ backup hỏng/rút?)."
  else
    mac_mount_disk
    trap mac_unmount_disk EXIT
  fi

  "$(dirname "$(readlink -f "$0")")/db-dump.sh" || die "Dump database thất bại."

  local ex=(--exclude-file="$HOMELAB_ETC/restic-excludes.txt" --exclude-caches)
  local p
  for p in $BACKUP_EXCLUDE_PATHS; do ex+=(--exclude="$p"); done

  log "restic backup → $repo"
  # shellcheck disable=SC2086
  restic -r "$repo" backup $BACKUP_PATHS "${ex[@]}" \
    --one-file-system --host homeserver --tag nightly --no-scan
  local rc=$?
  case $rc in
    0) ;;
    3) log "Cảnh báo: một số file không đọc được (mã 3) — snapshot vẫn được tạo." ;;
    *) die "restic backup thất bại (mã $rc)." ;;
  esac

  # shellcheck disable=SC2086
  restic -r "$repo" forget --host homeserver $RESTIC_KEEP || die "restic forget thất bại."
  [[ $target == mac ]] && mac_check_space
  date '+%F %T' >"$HOMELAB_STATE/backup-$target.last_ok"
  log "Backup $target xong. Snapshot gần nhất:"
  restic -r "$repo" snapshots --latest 1 --compact
}

hc_wrap "$hc" "Backup restic ($target)" main
