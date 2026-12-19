#!/bin/bash
# 双击运行：烧入和文件名对应的固件（烧全息版 → 全息版.bin）。连启动文件一起烧，不动已存的奖章和设置。烧完会问设备是哪一版。
cd "$(dirname "$0")" || exit 1
name="$(basename "$0" .command)"; bin="${name#烧}.bin"; boot="启动文件"
[ "$bin" = "全息版.bin" ] && model=holo || model=nano
py="$HOME/esp/bin/python"; dev="${JIANG_DEV:-/dev}"
end() { echo; echo "$1"; read -r -p "按回车关闭" _; exit "$2"; }

[ -f "$bin" ] || end "找不到 $bin，它要和这个文件放在一起。" 1
if ! "$py" -m esptool version >/dev/null 2>&1; then
  echo "第一次用，正在装烧录工具……"
  python3 -m venv "$HOME/esp" && "$py" -m pip install -q esptool || end "没装上，检查网络后再双击一次。" 1
fi

echo "要烧的是：$bin"
echo "等设备插上……"
for ((i = 0; i < 120; i++)); do
  ports=("$dev"/cu.usbmodem*)
  [ -e "${ports[0]}" ] && break
  sleep 1
done
[ -e "${ports[0]}" ] || end "没找到设备。换一根能传数据的线；或按住 BOOT 再插 USB。" 1
port="${ports[0]}"
if [ "${#ports[@]}" -gt 1 ]; then
  echo "找到好几个设备，选一个："
  select port in "${ports[@]}"; do [ -n "$port" ] && break; done
  [ -n "$port" ] || end "没有选设备。" 1
fi

if "$py" -m esptool --chip esp32s3 --port "$port" write_flash \
  0x0 "$boot/bootloader.bin" 0x8000 "$boot/partitions.bin" 0xe000 "$boot/boot_app0.bin" 0x10000 "$bin"; then
  echo; echo "写完了，正在问设备是哪一版……"
  "$py" "$boot/问版本.py" $model "$dev"; end "" $?
fi
end "没烧成。关掉连着设备的网页再试；还不行，按住 BOOT 插上 USB，再双击一次。或者带上上面的字来开个 issue。" 1
