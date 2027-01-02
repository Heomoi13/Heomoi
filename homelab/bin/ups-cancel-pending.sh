#!/usr/bin/env bash
# Lúc server khởi động: nếu UPS còn lệnh cắt điện ổ cắm đang chờ (offdelay 2 giờ sau khi server tắt vì mất điện),
# thì huỷ lệnh đó. Nếu không, UPS sẽ cắt điện đột ngột server và NAS đang chạy khi hết 2 giờ
# (ví dụ: có điện lại và chủ nhà bấm nút bật server sớm).
# Chạy bởi homelab-ups-cancel.service. Tài khoản NUT "upscancel" chỉ có quyền shutdown.stop.
. "$(dirname "$(readlink -f "$0")")/lib.sh"
require_root
load_config optional

PASS_FILE=/etc/homelab/ups-cancel.pass
UPS=ups@localhost

# Driver có thể cần vài giây sau khi khởi động mới trả lời
t=""
for _ in $(seq 1 12); do
  t=$(upsc "$UPS" ups.timer.shutdown 2>/dev/null) && [[ -n $t ]] && break
  sleep 5
done
[[ -n $t ]] || { log "LỖI: không đọc được ups.timer.shutdown — bỏ qua"; exit 0; }

if [[ $t =~ ^[0-9]+$ ]]; then
  log "UPS đang đếm ngược cắt điện ổ cắm ($t s) — huỷ"
  [[ -r $PASS_FILE ]] || { log "LỖI: thiếu $PASS_FILE"; tg_send "⚠️ UPS còn lệnh cắt điện sau ${t}s nhưng thiếu $PASS_FILE — không huỷ được. Chạy tay: upscmd -u upscancel $UPS shutdown.stop"; exit 1; }
  if upscmd -u upscancel -p "$(cat "$PASS_FILE")" "$UPS" shutdown.stop >/dev/null 2>&1; then
    sleep 5
    log "Đã huỷ. ups.timer.shutdown = $(upsc "$UPS" ups.timer.shutdown 2>/dev/null)"
    tg_send "🔁 Server bật lại khi UPS còn lệnh cắt điện chờ ${t}s — đã huỷ lệnh cắt (shutdown.stop)."
  else
    log "LỖI: upscmd shutdown.stop thất bại"
    tg_send "⚠️ Không huỷ được lệnh cắt điện của UPS (còn ${t}s) — server và NAS sẽ bị cắt điện đột ngột. Tắt máy có thứ tự trước thời điểm đó."
    exit 1
  fi
else
  log "Không có lệnh cắt điện đang chờ (ups.timer.shutdown = $t)"
fi
