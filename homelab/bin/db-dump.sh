#!/usr/bin/env bash
# Dump các Postgres chạy trong Docker ra DUMP_DIR (trên SSD), giữ 14 bản mới nhất cho mỗi DB.
# Danh sách lấy từ DB_DUMPS="container:user container:user" trong homelab.env.
# Kèm trạng thái host vào DUMP_DIR/host (ghi đè mỗi đêm, restic giữ lịch sử):
#   crontab của CRONTAB_USERS, danh sách + cấu hình container (đã bỏ biến môi trường),
#   bản sao nhất quán của các file SQLite trong SQLITE_DUMPS (dùng API backup của SQLite).
# Lỗi ở phần host chỉ ghi "LỖI:" vào log (báo cáo sáng sẽ thấy), không chặn backup.
# Backup dùng file dump thay vì chép thô thư mục dữ liệu Postgres (chép thô khi DB đang chạy có thể hỏng).
# Được các script backup gọi trước khi chạy; cũng chạy tay được.

. "$(dirname "$(readlink -f "$0")")/lib.sh"
require_root
load_config
require_vars DB_DUMPS DUMP_DIR

mkdir -p "$DUMP_DIR"
chmod 700 "$DUMP_DIR"
fail=0

for entry in $DB_DUMPS; do
  c=${entry%%:*} u=${entry#*:}
  if ! docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null | grep -q true; then
    log "❌ Container $c không chạy — bỏ qua"; fail=1; continue
  fi
  out="$DUMP_DIR/$c-$(date +%Y%m%d-%H%M%S).sql.gz"
  if docker exec "$c" pg_dumpall --clean --if-exists --username="$u" | gzip >"$out.part" \
    && gzip -t "$out.part"; then
    mv "$out.part" "$out"; chmod 600 "$out"
    log "✅ $c → $(basename "$out") ($(du -h "$out" | cut -f1))"
  else
    rm -f "$out.part"; log "❌ Dump $c thất bại"; fail=1; continue
  fi
  find "$DUMP_DIR" -maxdepth 1 -name "$c-*.sql.gz" -printf '%T@ %p\n' \
    | sort -rn | tail -n +15 | cut -d' ' -f2- | xargs -r rm -f
done

# ---------- Trạng thái host ----------
hd="$DUMP_DIR/host"
mkdir -p "$hd"
chmod 700 "$hd"

for u in ${CRONTAB_USERS:-}; do
  if crontab -l -u "$u" >"$hd/crontab-$u.txt.part" 2>/dev/null; then
    mv "$hd/crontab-$u.txt.part" "$hd/crontab-$u.txt"
  else
    echo "# $u không có crontab" >"$hd/crontab-$u.txt"; rm -f "$hd/crontab-$u.txt.part"
  fi
done

if command -v docker >/dev/null; then
  docker ps -a --format '{{.Names}}\t{{.Image}}\t{{.Status}}' >"$hd/docker-ps.txt" 2>/dev/null \
    || log "LỖI: không lấy được docker ps"
  ids=$(docker ps -aq)
  # Bỏ Config.Env (có thể chứa mật khẩu) trước khi ghi ra đĩa
  if [[ -n $ids ]] && docker inspect $ids 2>/dev/null | python3 -c '
import json, sys
d = json.load(sys.stdin)
for c in d:
    c.get("Config", {}).pop("Env", None)
json.dump(d, sys.stdout, indent=1)' >"$hd/docker-inspect.json.part"; then
    mv "$hd/docker-inspect.json.part" "$hd/docker-inspect.json"
  else
    rm -f "$hd/docker-inspect.json.part"; log "LỖI: không lấy được docker inspect"
  fi
fi

for f in ${SQLITE_DUMPS:-}; do
  [[ -f $f ]] || { log "LỖI: không thấy $f (SQLITE_DUMPS)"; continue; }
  d=$(basename "$(dirname "$f")")
  out="$hd/${d#.}-$(basename "$f").bak"  # bỏ dấu chấm đầu (.hermes → hermes) để file không bị ẩn
  if python3 - "$f" "$out.part" <<'PY'
import sqlite3, sys
src = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True, timeout=60)
dst = sqlite3.connect(sys.argv[2])
with dst:
    src.backup(dst)
dst.close(); src.close()
PY
  then
    mv "$out.part" "$out"; log "✅ SQLite $f → $(basename "$out") ($(du -h "$out" | cut -f1))"
  else
    rm -f "$out.part"; log "LỖI: sao lưu SQLite $f thất bại"
  fi
done
find "$hd" -maxdepth 1 -type f -exec chmod 600 {} +

exit $fail
