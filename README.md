<p align="center"><img src="docs/cover.svg" width="860" alt="豆包 on Linux"></p>

# 豆包 Linux 移植（Kali / Ubuntu · Wine）

[English](README.en.md) · MIT · Wine 11

把 **Windows 版豆包桌面客户端（官方 `Doubao.exe`）** 通过 Wine 跑在 Linux 桌面上，并附带一个命令行遥控器（CDP）。

不是网页壳，不是第三方仿制客户端，也不是「调用 API 的套壳软件」。跑的就是 Windows 上那个程序本体：同一套 Chromium 界面、同一套登录、同一套工作台与技能入口，只是换了运行环境。

```
┌─────────────────────────────────────────────┐
│  Linux 桌面（Kali / Ubuntu，X11 或 WSLg）    │
│                                             │
│   Wine 11 ──► Doubao.exe（官方客户端）       │
│                 │                           │
│                 ├─ Chromium 界面（原生窗口） │
│                 └─ CDP :9222 ──► kali_cdp.py │
│                                    ▲         │
│                          kali_doubao.sh      │
└─────────────────────────────────────────────┘
```

---

## 实测能力

在 Ubuntu 24.04 + WSLg（X11）、Wine 11.0、豆包 2.39.20（Chromium 147）上逐项点过：

| 能力 | 状态 | 说明 |
|---|---|---|
| 启动并显示完整界面（中文正常） | ✅ | 原生窗口，非截图、非网页 |
| 输入文字 → 发送 → 收到真实回复 | ✅ | 多行代码原样进框、缩进不丢、回复正确 |
| 左侧栏：新任务 / 新对话 / AI 创作 / 更多 | ✅ | 与 Windows 版一致 |
| 首页「对话 / 工作」切换 | ✅ | 工作台含 PPT、创意设计、云文档、云电脑、项目、技能 |
| 技能入口（PPT / 图片 / 视频 / 写作 / 更多） | ✅ 可点，🔒 需登录 | 未登录时按豆包自身逻辑拉起登录页，与 Windows 版行为一致 |
| 登录窗（手机号 / 飞书一键 / 抖音一键 / App 扫码） | ✅ | 二维码可正常渲染 |
| 「工作 · 本地电脑 / 云电脑」 | ✅ 入口存在，🔒 需登录 | 这是让 AI 直接操作电脑的官方通道 |
| 历史会话、最近列表 | ✅ | 写入本地 profile，重启保留 |
| 已运行时点图标激活 | ✅ <1s | `xdotool windowactivate` |

**性能（软件渲染、无 GPU 的 WSL；Kali 真机有核显通常更快）**

| 指标 | 数值 |
|---|---|
| 进程启动 → 窗口出现 | 7.3s |
| → CDP 操作通道就绪 | 8.6s |
| → 首页文字渲染完成 | 33s（优化前 91s） |
| 已运行 → 激活窗口 | <1s |
| 常驻内存（低内存模式） | 约 7.8GB（软件渲染偏高） |

> 推荐用法：`--install-autostart` 开机后台预热，之后点图标就是「已就绪的窗口」，等效秒开。

---

## 已知边界（先说清楚）

1. **技能要登录。** 豆包的 PPT / 图片 / 视频 / 写作 / 本地电脑全部挂在账号后面。未登录时点这些按钮，弹的是豆包自己的登录页——Windows 版同样如此。这是产品策略，不是移植缺陷。
2. **游客有额度。** 游客模式明确不支持生成图片和视频，聊天也有次数上限，用完后提示「已达使用上限，请登录以解锁该限制」。
3. **登录态不能从 Windows 复制。** cookie / LocalStorage / IndexedDB 整套搬过来会被服务端判定无效，页面会变成「该页面暂时不可用」。换设备登录只能本人授权一次（扫码或验证码），之后登录态写入 Wine profile，长期有效。
4. **Wine 下 Chromium 不响应 X11 键盘事件。** 这是已知的 Wine + Chromium 组合问题（XTEST / XSendEvent / XIM / ydotool 等十种方案实测均无效，记事本对照证明 Wine 键盘底座本身正常）。所以本项目的命令行通道用 CDP 直接操作页面，效果等同界面输入。
5. **内存偏高。** 无 GPU 时 Chromium 走 llvmpipe 软件渲染，常驻 8–10GB；开低内存模式约 7.8GB。有核显/独显的环境会明显下降。
6. **不要用 Wine 9 / 12.0-rc1。** Wine 9 白屏（缺 DirectComposition），12.0-rc1 报 Bad EXE。**用 Wine 11。**

---

## 快速开始

### 1. 安装 Wine 11

```bash
sudo dpkg --add-architecture i386
sudo mkdir -pm755 /etc/apt/keyrings
sudo wget -O /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key

# Kali 基于 Debian，把 bookworm 换成 `lsb_release -cs` 的结果
echo "deb [signed-by=/etc/apt/keyrings/winehq-archive.key] https://mirrors.tuna.tsinghua.edu.cn/wine-builds/debian/ bookworm main" | \
  sudo tee /etc/apt/sources.list.d/winehq.list

sudo apt update
sudo apt install -y --install-recommends winehq-stable
wine --version    # wine-11.x
```

### 2. 安装依赖

```bash
sudo apt install -y wine32:i386 libegl1 libgl1 x11-utils imagemagick \
                    xdotool wmctrl python3-websocket fonts-wqy-microhei
```

### 3. 放入豆包程序

本项目**不包含**豆包安装包。请在你拥有授权的 Windows 机器上安装官方豆包，然后把整个安装目录（保持 `app/Doubao.exe` 结构）复制到 Linux，例如 `~/Doubao`。

### 4. 启动

```bash
git clone https://github.com/quyinrui/kali-doubao.git
cd kali-doubao
bash kali_doubao.sh ~/Doubao      # 首次：建 Wine 前缀 + 装字体 + 启动
bash kali_doubao.sh               # 之后
```

### 5. 开机预热（可选，推荐）

```bash
bash kali_doubao.sh --install-autostart
```

---

## 命令行用法

```bash
bash kali_doubao.sh                      # 启动；已运行则 <1s 激活
bash kali_doubao.sh --preload            # 只预热，不弹窗
bash kali_doubao.sh --activate           # 把窗口拉到前台
bash kali_doubao.sh --bench              # 冷启动计时
bash kali_doubao.sh --mem                # 看内存/进程
bash kali_doubao.sh --reset              # 修复「该页面暂时不可用」（重建 profile）
bash kali_doubao.sh --no-lowmem          # 关掉低内存模式

# 遥控器
bash kali_doubao.sh --ask "用一句话解释什么是 Wine"
bash kali_doubao.sh --type "要填进输入框的文字"
bash kali_doubao.sh --send
bash kali_doubao.sh --body               # 读当前页面文字
bash kali_doubao.sh --shot ~/a.png        # 截图
bash kali_doubao.sh --home               # 回首页
bash kali_doubao.sh --work               # 切工作台
bash kali_doubao.sh --login              # 打开登录窗

# 让豆包写命令、本机直接执行（需已登录/有额度）
bash kali_doubao.sh --exec "列出 /var 下最大的 5 个目录" --yes
```

`--exec` 的链路是：把任务发给豆包 → 只取回它输出的代码块 → 打印出来 → 确认后在本机 bash 执行（`--yes` 跳过确认）。这是「豆包出命令、机器干活」的最小闭环。

---

## 原理

- **Wine 11** 提供 Windows 运行时，直接加载 `Doubao.exe`；界面由 Chromium 自己渲染，所以是原生窗口而不是截图转发。
- **`mscoree,mshtml`** 两个 DLL 覆盖为空，避免 Wine 自带的 .NET/IE 组件干扰 Chromium。
- **中文字体**：Chromium 的 DirectWrite 不读 `FontSubstitutes`，所以把一份中文字体的 name 表改名为 `Microsoft YaHei` 再注入 Wine 字体目录（`fonts/` 目录留空，见下方说明）。
- **CDP**：启动时带 `--remote-debugging-port=9222`，用 Python + websocket 直连页面，执行 `Input.insertText` / `Input.dispatchMouseEvent` / `Runtime.evaluate`。键盘事件在 Wine 下不可用，但 CDP 是渲染进程级别，完全可靠。
- **保活**：WSL 会回收 `nohup ... &` 起的后台进程，所以脚本里用 `sleep infinity` 挂住会话；真实 Kali 桌面不需要这一步。

---

## 排障

| 现象 | 原因 | 处理 |
|---|---|---|
| 全白窗口 | Wine 版本不对 | 换 Wine 11 |
| 中文变方块 | 字体没注入 | 删 `$WINEPREFIX/drive_c/windows/Fonts/msyh.ttf` 后重跑 |
| 「该页面暂时不可用」 | profile 被异常中断写坏 | `bash kali_doubao.sh --reset` |
| 启动即退 | 缺 32 位库 | 看 `~/doubao.log`；`sudo apt install wine32:i386` |
| 键盘打不进去 | Wine + Chromium 已知问题 | 用 `--type` / `--ask`（CDP） |
| 登录窗长时间转圈 | 首次加载慢 | 等 30–60s |
| 内存吃紧 | 软件渲染 | 关其他 Wine 程序；`--mem` 观察 |

---

## 关于字体

仓库**不附带** `msyh.ttf`（微软雅黑是商业字体，不能二次分发）。脚本检测到 `fonts/msyh.ttf` 才会注入，没有就跳过。

需要中文字体时，可以自己用 fontTools 改一份开源字体（如文泉驿微米黑、Noto Sans CJK）的 name 表：

```python
from fontTools.ttLib import TTFont
f = TTFont("wqy-microhei.ttc")          # 或任意中文字体
for rec in f["name"].names:
    if rec.nameID in (1, 4, 16):
        rec.string = "Microsoft YaHei"
    if rec.nameID == 6:
        rec.string = "MicrosoftYaHei"
f.save("fonts/msyh.ttf")
```

---

## 法律与免责声明

- 本项目**不包含**豆包客户端、安装包、账号数据或任何字节跳动的二进制文件；使用者需自行从官方渠道获取并遵守其用户协议。
- 「豆包」及相关商标归字节跳动所有；本项目为个人技术实践，与字节跳动无关联，未获其背书。
- 仓库不包含微软雅黑等商业字体。
- 本项目仅绕过「操作系统」这一层限制，不绕过账号、额度、付费等产品策略；请勿用于规避服务条款。
- 按 MIT 协议开源，使用风险自负。

## License

MIT
