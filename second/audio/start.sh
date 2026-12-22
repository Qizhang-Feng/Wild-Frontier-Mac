# Sourced by the keyboard launchers, after checking the emulator and package.
# Listen only for tagged music and effect numbers on this local game AVD.
# Closing the emulator ends the stream and closes the Mac player.
function wf2_start_sound() {
    local report="$base/logs/sound.log"
    if [[ ! -x audio/WF2Sound || ! -r audio/game.pcm ]]; then
        echo '缺少声音文件，游戏将继续以静音运行。'
        return 0
    fi
    : > "$report"
    wf2_adb logcat -v raw -s 'WF2Sound:I' </dev/null 2>>"$log" |
        audio/WF2Sound audio/game.pcm 2>"$report" &
    wf2_player_pid=$!
    for i in {1..30}; do
        if grep -qs 'Mac audio ready' "$report"; then
            echo 'Mac 声音已就绪。可在「游戏设置」中分别调整音乐和音效。'
            return 0
        fi
        if ! kill -0 "$wf2_player_pid" 2>/dev/null; then break; fi
        sleep 0.1
    done
    echo "声音设备尚未就绪，游戏将继续启动。详情请查看 $report"
}
