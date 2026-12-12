#!/bin/bash
# ============================================================
#  豆包 Linux 启动器 v5 · 移植版（Wine + 原生界面 + CDP 操作）
#
#  在 Kali / Ubuntu 上与 Windows 版豆包同一套程序、同一套界面：
#    · 同一个 Doubao.exe（不是网页壳，不是仿制客户端）
#    · 登录、对话、工作台、PPT/图片/视频技能入口全部是原界面
#
#  实测（Ubuntu 24.04 / WSL，i5-1235U，软件渲染）：
#    · 进程启动 → 窗口出现        7.3s
#    · → CDP 可连接               8.6s
#    · → 首页文字渲染完成         33s
#    · 已运行状态下点图标激活      <1s（等效“打开即用”）
#   Kali 有真实 Xorg + Intel 核显时通常明显更快。
#
#  用法：
#    ./kali_doubao.sh                     启动（已运行则 <1s 激活）
#    ./kali_doubao.sh --preload           后台预热，先不弹窗
#    ./kali_doubao.sh --install-autostart 开机自动预热（推荐，之后永远秒开）
#    ./kali_doubao.sh --activate          仅把窗口拉到前台
#    ./kali_doubao.sh --bench             冷启动计时（窗口/CDP/首屏）
#    ./kali_doubao.sh --mem               查看占用
#    ./kali_doubao.sh --reset             修复“页面暂时不可用”（重建 profile）
#    ./kali_doubao.sh --ask "你好"         直接提问并读回复
#    ./kali_doubao.sh --exec "磁盘占用最大的目录"   豆包出命令 → 本机执行
#    ./kali_doubao.sh --exec "..." --yes    不确认，直接执行
#    ./kali_doubao.sh --type "文字" / --send / --body / --shot [文件]
#    ./kali_doubao.sh --home / --work / --login   首页 / 工作台 / 登录窗
# ============================================================

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"

# Wine 前缀：优先用实测过的 .wine12-doubao
if [ -z "${WINEPREFIX:-}" ]; then
    if [ -d "$HOME/.wine12-doubao" ]; then WINEPREFIX="$HOME/.wine12-doubao"
    else WINEPREFIX="$HOME/.wine-doubao"; fi
fi
export WINEPREFIX
export WINEDLLOVERRIDES="mscoree,mshtml="
export WINEFSYNC=1
export WINEDEBUG=-all
LOG="${HOME}/doubao.log"
CDP_PORT="${CDP_PORT:-9222}"
AUTOSTART="$HOME/.config/autostart/doubao-preload.desktop"

# 实测最优：禁用 GPU 合成（比默认 wined3d 快 31%）+ 低内存模式
BASE_FLAGS="--disable-gpu --disable-gpu-compositing --remote-debugging-port=${CDP_PORT} --remote-allow-origins=*"
LOWMEM_FLAGS="--enable-low-end-device-mode --js-flags=--max-old-space-size=768 --renderer-process-limit=4 --disk-cache-size=268435456"
: "${DOUBAO_FLAGS:=}"   # 想彻底自定义就 export DOUBAO_FLAGS=...
LOWMEM=1

say() { echo "[豆包] $*"; }

EXE=""; DOUBAO_DIR=""

locate_doubao() {
    [ -n "$EXE" ] && return 0
    local cand d
    for cand in "$@"; do
        [ -n "$cand" ] || continue
        [ -d "$cand" ] || continue
        if [ -f "$cand/app/Doubao.exe" ]; then DOUBAO_DIR="$cand"; EXE="$cand/app/Doubao.exe"; return 0; fi
        if [ -f "$cand/Doubao.exe" ]; then DOUBAO_DIR="$cand"; EXE="$cand/Doubao.exe"; return 0; fi
    done
    for d in /media/*/*/[Dd]oubao /mnt/*/[Dd]oubao /opt/[Dd]oubao \
             "$HOME/Doubao" "$HOME/doubao" "$HOME/Desktop/Doubao" "$HOME/桌面/Doubao"; do
        [ -d "$d" ] || continue
        if [ -f "$d/app/Doubao.exe" ]; then DOUBAO_DIR="$d"; EXE="$d/app/Doubao.exe"; return 0; fi
        if [ -f "$d/Doubao.exe" ]; then DOUBAO_DIR="$d"; EXE="$d/Doubao.exe"; return 0; fi
    done
    return 1
}

is_running() { pgrep -f "[D]oubao.exe" >/dev/null 2>&1; }

activate() {
    command -v xdotool >/dev/null 2>&1 || return 1
    local WID
    WID=$(xdotool search --name "豆包" 2>/dev/null | head -1)
    [ -z "$WID" ] && return 1
    xdotool windowmap "$WID" 2>/dev/null
    xdotool windowactivate "$WID" 2>/dev/null
    xdotool windowraise "$WID" 2>/dev/null
    command -v wmctrl >/dev/null 2>&1 && wmctrl -ia "$WID" 2>/dev/null
    return 0
}

ensure_env() {
    [ -z "${DISPLAY:-}" ] && export DISPLAY=:0
    if ! xdpyinfo >/dev/null 2>&1; then
        say "错误：连不上图形界面（DISPLAY=$DISPLAY）。请在桌面终端里运行。"
        exit 1
    fi
    if ! command -v wine >/dev/null 2>&1; then
        say "错误：未安装 Wine。安装见 README 的「一、装 Wine 11」"
        exit 1
    fi
    local v
    v=$(wine --version 2>/dev/null | sed 's/wine-//' | cut -d- -f1 | cut -d. -f1)
    if [ "${v:-0}" -lt 10 ]; then
        say "错误：Wine ${v} 太旧，需要 10+（推荐 11，Wine 9 会白屏）"
        exit 1
    fi
}

install_font() {
    local FP="$WINEPREFIX/drive_c/windows/Fonts"
    mkdir -p "$FP" 2>/dev/null
    if [ -f "$HERE/fonts/msyh.ttf" ] && [ ! -f "$FP/msyh.ttf" ]; then
        cp -f "$HERE/fonts/msyh.ttf" "$FP/" 2>/dev/null
        local KEY
        KEY=$(printf 'HKLM\134Software\134Microsoft\134Windows NT\134CurrentVersion\134Fonts')
        wine reg add "$KEY" \
            /v 'Microsoft YaHei (TrueType)' /t REG_SZ /d msyh.ttf /f >/dev/null 2>&1
        say "中文字体已安装（msyh.ttf）"
    fi
}

user_data_dir() {
    local u
    for u in "$WINEPREFIX"/drive_c/users/*/AppData/Local/Doubao/"User Data"; do
        [ -d "$u" ] && { echo "$u"; return 0; }
    done
    echo "$WINEPREFIX/drive_c/users/$(whoami)/AppData/Local/Doubao/User Data"
}

clean_userdata() {
    local u sz
    for u in "$WINEPREFIX"/drive_c/users/*/AppData/Local/Doubao/"User Data"; do
        [ -d "$u" ] || continue
        sz=$(du -sm "$u" 2>/dev/null | cut -f1); sz=${sz:-0}
        if [ "$sz" -gt 800 ]; then
            rm -rf "$u"; say "清理 ${sz}MB 缓存"
        fi
    done
}

boot_prefix() {
    if [ ! -d "$WINEPREFIX" ]; then
        say "首次创建 Wine 前缀（约 1 分钟）..."
        wineboot -u >/dev/null 2>&1
        wineserver -w
    fi
}

cdp_ready() { curl -s -m 1 "http://127.0.0.1:${CDP_PORT}/json/version" 2>/dev/null | grep -q Browser; }

start_app() {
    local wait_flag="${1:-wait}"
    local T0; T0=$(date +%s.%N)
    clean_userdata
    boot_prefix
    install_font

    local FLAGS="$BASE_FLAGS"
    [ "$LOWMEM" = "1" ] && FLAGS="$FLAGS $LOWMEM_FLAGS"
    [ -n "$DOUBAO_FLAGS" ] && FLAGS="$DOUBAO_FLAGS"

    say "启动中（软件渲染约 30–60s；有 GPU 时更快）"
    cd "$(dirname "$EXE")" || exit 1
    nohup wine "$(basename "$EXE")" $FLAGS > "$LOG" 2>&1 &
    sleep 2
    is_running || { say "进程未起来，日志：$LOG"; tail -10 "$LOG"; exit 1; }

    if [ "$wait_flag" = "nowait" ]; then
        say "后台预热中；之后点图标即秒开"
        exit 0
    fi

    local i WID
    for i in $(seq 1 60); do
        sleep 0.5
        WID=$(xdotool search --name "豆包" 2>/dev/null | head -1)
        [ -n "$WID" ] && break
    done
    [ -n "${WID:-}" ] && say "窗口已出现（$(awk "BEGIN{printf \"%.1f\", $(date +%s.%N)-$T0}")s）"

    for i in $(seq 1 60); do
        sleep 1
        cdp_ready && break
    done
    say "操作通道就绪（$(awk "BEGIN{printf \"%.1f\", $(date +%s.%N)-$T0}")s）"

    for i in $(seq 1 40); do
        sleep 2
        if command -v python3 >/dev/null 2>&1 && [ -f "$HERE/kali_cdp.py" ]; then
            local L
            L=$(CDP_PORT="$CDP_PORT" python3 "$HERE/kali_cdp.py" body 2>/dev/null | head -c 200)
            [ ${#L} -gt 10 ] && { say "界面已就绪（$(awk "BEGIN{printf \"%.1f\", $(date +%s.%N)-$T0}")s）"; break; }
        else
            sleep 3; break
        fi
    done
    say "之后点图标或再跑本脚本，都会 <1s 秒激活"
}

do_reset() {
    local UD; UD="$(user_data_dir)"
    pkill -9 -f "[D]oubao.exe" 2>/dev/null
    wineserver -k 2>/dev/null
    sleep 3
    if [ -d "$UD" ]; then
        mv "$UD" "$UD.bak.$(date +%m%d%H%M%S)" && say "已备份旧 profile，下次启动自动重建"
    fi
}

do_exec() {
    local task="${1:-}" auto=0
    [ -z "$task" ] && { say "用法: $0 --exec \"要做什么\" [--yes]"; exit 1; }
    [ "${2:-}" = "--yes" ] && auto=1
    say "让豆包写命令：$task"
    local code
    code=$(cdp_call code "你是 Kali Linux 的运维助手。只输出一个可直接在 bash 里执行的命令块，不要任何解释、不要前后缀。任务：$task") || true
    if [ -z "$code" ] || [ "$code" = "NO_CODE" ]; then
        say "豆包没有返回可执行代码（可能被登录拦截或回复异常）"
        exit 1
    fi
    echo "──────── 将要执行 ────────"
    printf '%s\n' "$code"
    echo "──────────────────────────"
    if [ "$auto" != "1" ]; then
        local yn
        read -r -p "执行？[y/N] " yn
        case "$yn" in y|Y) ;; *) say "已取消"; exit 0 ;; esac
    fi
    say "执行中..."
    bash -lc "$code"
    local rc=$?
    say "退出码：$rc"
    return $rc
}

# ---------- 分发 ----------
MODE="${1:-run}"

cdp_call() {
    command -v python3 >/dev/null 2>&1 || { say "需要 python3"; exit 1; }
    [ -f "$HERE/kali_cdp.py" ] || { say "缺少 kali_cdp.py"; exit 1; }
    CDP_PORT="$CDP_PORT" python3 "$HERE/kali_cdp.py" "$@"
}

case "$MODE" in
    --no-lowmem) LOWMEM=0; shift; MODE="${1:-run}" ;;
esac

case "$MODE" in
    --cdp|--status|--body)        cdp_call "${MODE#--}" ;;
    --shot)                        cdp_call shot "${2:-/tmp/doubao_shot.png}" ;;
    --type)                        cdp_call type "${2:-}" ;;
    --send)                        cdp_call send ;;
    --ask)                         [ -n "${2:-}" ] || { say "用法: $0 --ask \"问题\""; exit 1; }; cdp_call ask "$2" ;;
    --exec)                        [ -n "${2:-}" ] || { say "用法: $0 --exec \"要做什么\" [--yes]"; exit 1; }; do_exec "$2" "${3:-}" ;;
    --home)                        cdp_call home ;;
    --work)                        cdp_call work ;;
    --login)                       cdp_call login ;;
    --mem)
        free -m | head -2
        ps -eo rss,comm --sort=-rss 2>/dev/null | head -6
        ;;
    --reset|reset)
        do_reset ;;
    --activate|activate)
        ensure_env
        if is_running && activate; then say "窗口已激活"; else say "豆包未运行"; exit 1; fi ;;
    --preload|preload)
        ensure_env
        is_running && exit 0
        locate_doubao || { say "找不到豆包目录"; exit 1; }
        start_app nowait ;;
    --bench)
        ensure_env
        if is_running; then say "豆包已在运行，先关闭再测冷启动"; exit 1; fi
        locate_doubao || { say "找不到豆包目录"; exit 1; }
        start_app wait ;;
    --install-autostart|install-autostart)
        mkdir -p "$(dirname "$AUTOSTART")"
        cat > "$AUTOSTART" <<EOF
[Desktop Entry]
Type=Application
Name=豆包预热
Comment=登录后后台准备豆包，实现秒开
Exec=bash $HERE/kali_doubao.sh --preload
Hidden=false
NoDisplay=false
X-GNOME-Autostart-enabled=true
EOF
        say "已安装开机预热：$AUTOSTART"
        say "下次登录系统后豆包自动在后台就绪，点图标秒开"
        say "取消：bash $0 --uninstall-autostart" ;;
    --uninstall-autostart|uninstall-autostart)
        rm -f "$AUTOSTART"; say "已取消开机预热" ;;
    run|"")
        ensure_env
        if is_running && activate; then say "豆包已在运行，窗口已激活（<1s）"; exit 0; fi
        locate_doubao "${2:-}" || { say "找不到豆包目录。用法：$0 /path/to/Doubao"; exit 1; }
        start_app wait ;;
    *)
        ensure_env
        if is_running && activate; then say "窗口已激活"; exit 0; fi
        locate_doubao "$1" || { say "找不到 $1"; exit 1; }
        start_app wait ;;
esac
