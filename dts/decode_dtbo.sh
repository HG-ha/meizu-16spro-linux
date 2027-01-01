#!/usr/bin/env bash
set -euo pipefail
export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"
DIR="$(cd "$(dirname "$0")" && pwd)"

docker run --rm -v "$DIR:/dts" ubuntu:24.04 bash -euo pipefail -c '
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends device-tree-compiler python3 >/dev/null
  python3 - <<PY
import struct
d = open("/dts/stock-dtbo.img", "rb").read()
magic, total_size, hdr_size, entry_size, entry_count, entries_offset, page_size, version = struct.unpack(">8I", d[:32])
print(f"magic={hex(magic)} total={total_size} entries={entry_count}")
for i in range(entry_count):
    off = entries_offset + i * entry_size
    dt_size, dt_offset, id_, rev = struct.unpack(">4I", d[off:off+16])
    print(f"  entry {i}: size={dt_size} off={dt_offset} id={id_} rev={rev}")
    open(f"/dts/dtbo_{i}.dtb", "wb").write(d[dt_offset:dt_offset+dt_size])
PY
  dtc -I dtb -O dts /dts/dtbo_4.dtb -o /dts/dtbo_4.dts 2>/dev/null
  wc -l /dts/dtbo_4.dts
  grep -n -iE "gt9886|goodix|fts|touch|sofef00" /dts/dtbo_4.dts | head -n 50
'
