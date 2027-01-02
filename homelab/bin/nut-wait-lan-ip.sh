#!/usr/bin/env bash
# ExecStartPre của nut-server (drop-in 10-homelab-wait-lan-ip.conf).
# Chờ tối đa NUT_WAIT_IP_SECS (mặc định 60) giây cho tới khi mọi IP trong các dòng LISTEN
# của upsd.conf đã gán trên máy. Không bao giờ chặn upsd khởi động (luôn exit 0).
conf=${1:-/etc/nut/upsd.conf}
max=${NUT_WAIT_IP_SECS:-60}
for ip in $(awk '$1=="LISTEN" {print $2}' "$conf" 2>/dev/null); do
  [[ $ip == 127.0.0.1 || $ip == ::1 || $ip == 0.0.0.0 || $ip == :: ]] && continue
  for ((i = 0; ; i++)); do
    ip -o addr show | awk '{sub(/\/.*/, "", $4); print $4}' | grep -qxF "$ip" && break
    if ((i >= max)); then
      echo "nut-wait-lan-ip: IP $ip chưa có sau ${max} s — upsd có thể chỉ nghe 127.0.0.1" >&2
      break
    fi
    sleep 1
  done
done
exit 0
