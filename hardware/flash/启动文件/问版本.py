# 通过 USB 问设备现在是哪一版。用法：问版本.py <holo|nano> <端口所在目录>
import glob, json, sys, time
import serial

want, dev = sys.argv[1], sys.argv[2]
names = {"holo": "全息版", "nano": "小方块版"}
end = time.time() + 40
hinted = False
while time.time() < end:
    for port in glob.glob(dev + "/cu.usbmodem*"):
        try:
            s = serial.Serial()
            s.port, s.baudrate, s.timeout = port, 115200, 0.5
            s.dtr = s.rts = False          # 不要把设备带进下载模式
            s.open()
            try:
                time.sleep(0.5)
                s.reset_input_buffer()
                s.write(b"INFO\n")
                stop = time.time() + 3
                while time.time() < stop:
                    line = s.readline().decode("utf-8", "ignore").strip()
                    i = line.find('{"chip"')
                    if i < 0:
                        continue
                    info = json.loads(line[i:])
                    model = info.get("model")
                    if model == want:
                        print(f"设备回答：{names[model]}，烧进去了。")
                        if info.get("fw", 0) >= 3:
                            s.write(b"PARTY\n")
                            s.flush()
                            print("看设备：正在放一次开奖彩纸，5 秒。")
                            stop = time.time() + 9
                            while time.time() < stop:
                                line = s.readline().decode("utf-8", "ignore").strip()
                                if line.startswith("PARTY frames="):
                                    n, ms = (int(x.split("=")[1]) for x in line.split()[1:3])
                                    print(f"放完了，平均每秒 {n * 1000 / max(ms, 1):.0f} 帧。")
                                    break
                        print("没配对过的话，屏幕上会写「打开讲奖 添加硬件」。")
                        sys.exit(0)
                    print("设备回答：" + (names.get(model) or "还是旧固件") + "，没换成。")
                    sys.exit(2)
            finally:
                s.close()
        except (OSError, ValueError):
            pass
    if not hinted and time.time() > end - 30:
        print("设备还没回答。把 USB 拔掉重插一次，我继续等……")
        hinted = True
    time.sleep(1)
print("设备一直没回答，不能确定是哪一版。")
sys.exit(3)
