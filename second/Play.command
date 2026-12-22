#!/bin/bash
# Keep the SDK, ADB state and Android data disk local to this copy.
set -eu
cd -- "$(dirname "$0")"
base=$PWD
mkdir -p logs
echo "《荒凉国度 2》Mac 兼容工具  ·  两种画面模式共用存档。"
if [[ "${1:-}" != --sharp && -n "${1:-}" ]]; then echo "Usage: Play.command [--sharp]"; exit 2; fi
if ! shasum -a 256 -c work/audio/sound.sha256; then
    echo "声音版文件校验未通过，已停止。"
    exit 1
fi
cd work
export HOME="$PWD/home" TMPDIR="$PWD/tmp/"
export ANDROID_SDK_ROOT="$PWD/sdk" ANDROID_HOME="$PWD/sdk"
export ANDROID_SDK_HOME="$HOME" ANDROID_EMULATOR_HOME="$HOME/.android"
export ANDROID_USER_HOME="$HOME/.android" ANDROID_AVD_HOME="$HOME/.android/avd"
export ANDROID_ADB_SERVER_PORT=5147 ADB_MDNS_AUTO_CONNECT=0 ADB_MDNS=0 ADB_LOCAL_TRANSPORT_MAX_PORT=5585
mkdir -p "$TMPDIR" "$ANDROID_AVD_HOME"
tools="$ANDROID_SDK_ROOT/emulator"
data="$ANDROID_AVD_HOME/WF2Mac.avd"
log="$base/logs/play-hd.log"
function wf2_adb() {
    "$ANDROID_SDK_ROOT/platform-tools/adb" -P 5147 -s emulator-5576 "$@"
}
function wf2_device() {
    wf2_adb emu avd name 2>/dev/null | tr -d '\r' | head -n 1
}
function wf2_property() {
    wf2_adb shell getprop "$1" 2>/dev/null | tr -d '\r\n'
}
function wf2_ready() {
    [[ "$(wf2_device)" = WF2Mac && "$(wf2_property ro.kernel.qemu)" = 1 &&
       "$(wf2_property sys.boot_completed)" = 1 && "$(wf2_property gsm.sim.state)" = READY ]]
}
function wf2_in_game() {
    wf2_adb shell dumpsys window windows | grep 'mCurrentFocus=' | grep -Fq "$pkg/"
}
[[ -f "$data/config.ini" && -x "$tools/emulator" ]] || {
    echo "找不到 WF2 模拟器，请检查 work 文件夹。"
    exit 1
}
if [[ ! -x pixel/WF2Pixel || ! -x hd/WF2HD || ! -s hd/detail.bin || ! -s hd/glyphs.bin || ! -f hd/Pixel.metal || ! -f pixel/bridge.py || ! -f pixel/display.sb ]]; then
    echo "缺少高清版窗口文件，请重新运行 build.sh。"
    exit 1
fi
wf2_adb start-server
if [[ -n "$(wf2_device)" ]] || /usr/sbin/lsof -nP -iTCP:5576 -iTCP:18576 -sTCP:LISTEN -t >/dev/null; then
    echo "游戏或模拟器已在运行，或本机端口已被占用。"
    echo "请先按 V，看到已保存后关闭原游戏窗口。等它退出，再双击高清版。"
    exit 1
fi
printf 'avd.ini.encoding=UTF-8\npath=%s\npath.rel=avd/WF2Mac.avd\ntarget=android-16\n' "$data" > "$ANDROID_AVD_HOME/WF2Mac.ini"
mkdir -p "$HOME/Library/Caches/TemporaryItems/avd/running"
echo "正在启动高清版，请保持终端打开，约半分钟后出现游戏窗口。"
# -skin is a per-run override. Leave config.ini and the save disk in place.
/usr/bin/sandbox-exec -f "$PWD/pixel/display.sb" "$tools/emulator" -avd WF2Mac \
    -no-window -skin 400x240 -grpc 18576 -grpc-use-token \
    -gpu swiftshader_indirect -accel off -port 5576 -use-keycode-forwarding -no-snapshot -no-boot-anim \
    -prop dalvik.vm.heapstartsize=24m -prop dalvik.vm.heapminfree=4m \
    -prop dalvik.vm.heapmaxfree=8m -prop dalvik.vm.heaptargetutilization=0.65 > "$log" 2>&1 &
emu_pid=$!
entry="$HOME/Library/Caches/TemporaryItems/avd/running/pid_$emu_pid.ini"
function wf2_shutdown() {
    if kill -0 "$emu_pid" 2>/dev/null; then
        if [[ -f "$entry" && "$(wf2_device)" = WF2Mac ]] && grep -qx 'port.serial=5576' "$entry"; then
            wf2_adb emu kill >/dev/null 2>&1 || kill -TERM "$emu_pid" 2>/dev/null || true
        else
            kill -TERM "$emu_pid" 2>/dev/null || true
        fi
        wait "$emu_pid" 2>>"$log" || true
    fi
}
trap wf2_shutdown EXIT
trap 'exit 1' HUP INT TERM
for n in {1..120}; do
    if [[ -n "${emu_pid:-}" ]] && ! kill -0 "$emu_pid" 2>/dev/null; then
        echo "模拟器已退出，请查看 $log"
        tail -n 10 "$log"
        exit 1
    fi
    if wf2_ready; then break; fi
    sleep 2
done
if ! wf2_ready; then
    echo "未能确认二代专用模拟器已就绪，请检查 $log"
    exit 1
fi
if [[ "$(wf2_property dalvik.vm.heapminfree)" != 4m || "$(wf2_property dalvik.vm.heapstartsize)" != 24m ]]; then
    echo "当前模拟器没有加载游戏所需的内存设置。请先关闭模拟器窗口，再双击 Play.command。"
    exit 1
fi
pkg=kr.co.cozysoft.wf2
if [[ ! -f "$entry" ]] || ! grep -qx 'grpc.port=18576' "$entry" || ! grep -q '^grpc.token=.' "$entry"; then
    echo "本地显示服务未就绪，请查看 $log"
    exit 1
fi
if ! cmp -s audio/sound.sha256 audio/installed.sha256 || ! wf2_adb shell pm path "$pkg" | grep -q '^package:'; then
    echo "正在更新本地兼容版本，保留原有存档。请等待游戏自动启动。"
    wf2_adb push "$base/work/audio/WF2-Sound.apk" /data/local/tmp/WildFrontier2.apk
    result=$(wf2_adb shell pm install -r /data/local/tmp/WildFrontier2.apk | tr -d '\r')
    if ! grep -qx 'Success' <<< "$result"; then
        echo "安装未成功。未清除数据。"
        echo "$result"
        exit 1
    fi
    cp audio/sound.sha256 audio/installed.sha256
    echo "首次安装若看到白底 안내 和 Touch the Screen，点一下画面。关闭游戏窗口，等模拟器退出后再启动一次即可。"

fi
wf2_adb shell svc power stayon true
wf2_adb shell input keyevent 82
sleep 2
# Android initializes the virtual SIM during boot. Apply the Korean KT profile last.
wf2_adb shell setprop gsm.sim.operator.numeric 45008
if [[ "$(wf2_property gsm.sim.operator.numeric)" != 45008 ]]; then
    echo "专用模拟器的虚拟 SIM 设置未生效，已停止。"
    exit 1
fi
source "$base/audio/start.sh"
wf2_start_sound
wf2_adb shell am start -W -n "$pkg/.Main"
for n in {1..15}; do
    if wf2_in_game; then break; fi
    sleep 1
done
if ! wf2_in_game; then
    echo "游戏未进入前台。请稍后再次双击 Play.command。"
    exit 1
fi
if grep -qx gold audio/shop-mode; then echo "本地金币商城已启用。"; fi
echo "点击标题进入，认证提示选择右侧 아니오（N），点两次。韩文版开始游戏为左上角的 시작하기。"
cat <<'KEYS'
点左上角“开始游戏”。点击游戏画面使其获得焦点，使用英文输入法。
    移动    W A S D 或方向键       普攻、交谈    空格 / J
    技能    K U L I O P 或 1–6    切换快捷栏    Q
    步枪手初始技能    K 校准射击    L 格挡（按住）
    菜单    M    右上角返回    X    存档    V
    底部居中确认    回车    教学提示    F    右下角 OK    J
按键对应屏幕位置。选择“是/否”请直接点鼠标。退出前请等“已保存”提示。
KEYS
echo "⌘0 适合屏幕，⌘F 切换全屏。按 V 存档成功后再关闭窗口。"
if [[ "${1:-}" == --sharp ]]; then
    ( cd pixel && exec ./WF2Pixel "$emu_pid" WF2Mac 5576 400 240 ) 2>>"$log"
    exit 0
fi
echo "高清模式按 ⌘E 对比原始像素。"
( cd hd && exec ./WF2HD "$emu_pid" WF2Mac 5576 400 240 ) 2>>"$log"
