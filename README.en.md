<p align="center"><img src="docs/cover.svg" width="860" alt="Doubao on Linux"></p>

# Doubao on Linux (Kali / Ubuntu · Wine)

Run the **official Windows desktop client of Doubao (`Doubao.exe`)** on a Linux desktop through Wine, with a small CDP-based remote control.

This is not a web wrapper, not a third-party clone, and not an "API client". It launches the very same binary you run on Windows: same Chromium UI, same login, same workspace and skill entries. Only the runtime changes.

[中文说明](README.md)

```
┌─────────────────────────────────────────────┐
│  Linux desktop (Kali / Ubuntu, X11 or WSLg) │
│                                             │
│   Wine 11 ──► Doubao.exe (official client)  │
│                 │                           │
│                 ├─ Chromium UI (native win) │
│                 └─ CDP :9222 ──► kali_cdp.py│
│                                    ▲        │
│                          kali_doubao.sh     │
└─────────────────────────────────────────────┘
```

---

## What was actually tested

Ubuntu 24.04 + WSLg (X11), Wine 11.0, Doubao 2.39.20 (Chromium 147):

| Capability | Status | Notes |
|---|---|---|
| Launch and render the full UI (CJK correct) | ✅ | Native window, not a screenshot stream |
| Type → send → receive a real reply | ✅ | Multi-line code keeps indentation, reply is correct |
| Sidebar: new task / new chat / AI creation / more | ✅ | Identical to Windows |
| Home "Chat / Work" switch | ✅ | Workbench: PPT, design, docs, cloud PC, projects, skills |
| Skill entries (PPT / image / video / writing / more) | ✅ clickable, 🔒 login required | Unauthenticated clicks open Doubao's own login page, same as on Windows |
| Login window (phone / Feishu / Douyin / QR) | ✅ | QR renders correctly |
| "Work · Local computer / Cloud computer" | ✅ present, 🔒 login required | The official channel that lets the AI operate a machine |
| History and recent list | ✅ | Stored in the local profile, survives restarts |
| Activate while running | ✅ <1s | `xdotool windowactivate` |

**Performance** (software rendering, no GPU; a real Kali machine with an iGPU is faster):

| Metric | Value |
|---|---|
| Process start → window appears | 7.3s |
| → CDP reachable | 8.6s |
| → home screen painted | 33s (down from 91s) |
| Running → window activated | <1s |
| Resident memory (low-memory mode) | ~7.8GB |

> Recommended: `--install-autostart` preloads it in the background at login, so clicking the icon is effectively instant.

---

## Known limits

1. **Skills require an account.** PPT / image / video / writing / local computer are all behind Doubao's login. Clicking them while logged out opens the official login page — exactly what Windows does. This is product policy, not a porting defect.
2. **Guest mode is quota-limited.** Guest mode explicitly refuses image and video generation, and chat has a usage cap ("reached the limit, please sign in").
3. **Login state cannot be copied from Windows.** Cookies / LocalStorage / IndexedDB migrated wholesale are rejected server-side and the page turns into "temporarily unavailable". Sign in once on the new device; the session is then stored in the Wine profile.
4. **Chromium under Wine ignores X11 keyboard events.** Known Wine + Chromium issue (XTEST, XSendEvent, XIM, ydotool — ten approaches tested, all failed; Notepad proves the Wine keyboard stack itself works). Hence the CDP channel: it drives the renderer directly, equivalent to typing and clicking.
5. **Memory is high.** Without a GPU, Chromium falls back to llvmpipe: 8–10GB resident, ~7.8GB in low-memory mode.
6. **Do not use Wine 9 or 12.0-rc1.** Wine 9 shows a white window (missing DirectComposition); 12.0-rc1 fails with Bad EXE. **Use Wine 11.**

---

## Quick start

### 1. Install Wine 11

```bash
sudo dpkg --add-architecture i386
sudo mkdir -pm755 /etc/apt/keyrings
sudo wget -O /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key

# Kali is Debian-based: replace bookworm with `lsb_release -cs`
echo "deb [signed-by=/etc/apt/keyrings/winehq-archive.key] https://dl.winehq.org/wine-builds/debian/ bookworm main" | \
  sudo tee /etc/apt/sources.list.d/winehq.list

sudo apt update
sudo apt install -y --install-recommends winehq-stable
wine --version    # wine-11.x
```

### 2. Dependencies

```bash
sudo apt install -y wine32:i386 libegl1 libgl1 x11-utils imagemagick \
                    xdotool wmctrl python3-websocket fonts-wqy-microhei
```

### 3. Add the Doubao client

This repo does **not** ship the client. Install Doubao on a Windows machine you own a licence for, then copy the whole install directory (keeping `app/Doubao.exe`) to Linux, e.g. `~/Doubao`.

### 4. Run

```bash
git clone https://github.com/quyinrui/kali-doubao.git
cd kali-doubao
bash kali_doubao.sh ~/Doubao      # first run: prefix + font + launch
bash kali_doubao.sh               # afterwards
```

### 5. Optional: preload at login

```bash
bash kali_doubao.sh --install-autostart
```

---

## CLI

```bash
bash kali_doubao.sh                      # launch; activate in <1s if running
bash kali_doubao.sh --preload            # warm up without showing a window
bash kali_doubao.sh --activate           # bring the window to front
bash kali_doubao.sh --bench              # cold-start timing
bash kali_doubao.sh --mem                # memory / processes
bash kali_doubao.sh --reset              # rebuild profile after "page unavailable"
bash kali_doubao.sh --no-lowmem          # disable low-memory mode

# remote control
bash kali_doubao.sh --ask "explain Wine in one sentence"
bash kali_doubao.sh --type "text to put in the box"
bash kali_doubao.sh --send
bash kali_doubao.sh --body               # dump current page text
bash kali_doubao.sh --shot ~/a.png        # screenshot
bash kali_doubao.sh --home               # back to home
bash kali_doubao.sh --work               # switch to the workbench
bash kali_doubao.sh --login              # open the login window

# let Doubao write a command, run it locally (requires sign-in / quota)
bash kali_doubao.sh --exec "list the 5 largest dirs under /var" --yes
```

`--exec` chain: send the task → take only the code block from the reply → print it → run it in the local bash after confirmation (`--yes` skips confirmation).

---

## How it works

- **Wine 11** provides the Windows runtime and loads `Doubao.exe` directly; the UI is rendered by Chromium itself, so it is a real native window.
- **`mscoree,mshtml`** are overridden to empty so Wine's .NET/IE shims do not interfere with Chromium.
- **CJK font**: Chromium's DirectWrite ignores `FontSubstitutes`, so a CJK font is renamed to `Microsoft YaHei` in its name table and dropped into the Wine font directory.
- **CDP**: the app is started with `--remote-debugging-port=9222`; a small Python client drives `Input.insertText`, `Input.dispatchMouseEvent` and `Runtime.evaluate`.
- **Keep-alive**: WSL reclaims `nohup ... &` children, so the helper scripts hold the session with `sleep infinity`; a real Kali desktop does not need this.

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Fully white window | wrong Wine version | use Wine 11 |
| CJK shown as boxes | font not injected | delete `$WINEPREFIX/drive_c/windows/Fonts/msyh.ttf` and rerun |
| "Page temporarily unavailable" | profile corrupted by an unclean exit | `bash kali_doubao.sh --reset` |
| Exits immediately | missing 32-bit libs | check `~/doubao.log`; `sudo apt install wine32:i386` |
| Keyboard does nothing | Wine + Chromium issue | use `--type` / `--ask` (CDP) |
| Login window spins for a long time | slow first load | wait 30–60s |
| High memory | software rendering | close other Wine apps; watch with `--mem` |

---

## Fonts

The repo does **not** ship `msyh.ttf` (Microsoft YaHei is a commercial font and cannot be redistributed). The script only injects a font if `fonts/msyh.ttf` exists.

To build one from an open CJK font with fontTools:

```python
from fontTools.ttLib import TTFont
f = TTFont("wqy-microhei.ttc")
for rec in f["name"].names:
    if rec.nameID in (1, 4, 16):
        rec.string = "Microsoft YaHei"
    if rec.nameID == 6:
        rec.string = "MicrosoftYaHei"
f.save("fonts/msyh.ttf")
```

---

## Legal

- This repo contains **no** Doubao client, installer, account data or any ByteDance binary. Users must obtain the client from official channels and follow its terms of service.
- "Doubao" and related marks belong to ByteDance. This is a personal technical experiment, not affiliated with or endorsed by ByteDance.
- No commercial fonts are included.
- This project only works around the operating-system boundary; it does not bypass accounts, quotas or paid features.
- MIT licensed. Use at your own risk.

## License

MIT
