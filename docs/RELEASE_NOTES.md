## 这是什么

把 **Windows 版豆包桌面客户端（官方 `Doubao.exe`）** 通过 Wine 跑在 Linux 桌面上。

不是网页壳，不是第三方仿制客户端，也不是套壳调 API。跑的就是 Windows 上那个程序本体：同一套 Chromium 界面、同一套登录、同一套工作台与技能入口，只是换了运行环境。

## 环境要求

- Linux 桌面，X11（Kali / Ubuntu / Debian）
- Wine **11.0**（Wine 9 白屏，Wine 12.0-rc1 报 Bad EXE）
- 32 位库：`wine32:i386`
- 豆包客户端 **需自行获取**（本仓库不含任何字节跳动二进制文件）

## 快速开始

```bash
git clone https://github.com/quyinrui/kali-doubao.git
cd kali-doubao
bash kali_doubao.sh /path/to/Doubao     # 首次：建前缀 + 装字体 + 启动
bash kali_doubao.sh                     # 之后
```

开机预热（推荐，之后点图标等效秒开）：

```bash
bash kali_doubao.sh --install-autostart
```

## 实测数据

环境：Ubuntu 24.04 + WSLg、Wine 11.0、豆包 2.39.20（Chromium 147）、i5-1235U、无 GPU。

| 指标 | 数值 |
|---|---|
| 进程启动 → 窗口出现 | 7.3s |
| → CDP 操作通道就绪 | 8.6s |
| → 首页渲染完成 | 33s（优化前 91s） |
| 已运行 → 激活窗口 | <1s |
| 常驻内存（低内存模式） | 约 7.8GB（llvmpipe 软件渲染） |

## 命令行遥控

Wine 下 Chromium 不吃 X11 键盘事件，所以本项目用 CDP 直接操作渲染进程：

```bash
bash kali_doubao.sh --ask "用一句话解释什么是 Wine"
bash kali_doubao.sh --type "文字" && bash kali_doubao.sh --send
bash kali_doubao.sh --body
bash kali_doubao.sh --shot ~/a.png
bash kali_doubao.sh --exec "列出 /var 下最大的 5 个目录" --yes
bash kali_doubao.sh --reset      # 修复「该页面暂时不可用」
```

## 已知边界

1. 技能（PPT / 图片 / 视频 / 写作 / 本地电脑）需登录，未登录弹豆包自己的登录页，与 Windows 版一致。
2. 游客模式不支持生成图片和视频，聊天有次数上限。
3. 登录态无法从其他设备复制，需本人扫码或验证码授权一次，之后写入 Wine profile 长期有效。
4. 键盘注入无效，只能走 CDP。
5. 无 GPU 时内存偏高（8–10GB，低内存模式约 7.8GB）。

## 不包含什么

- 豆包客户端、安装包、账号数据
- 微软雅黑等商业字体（仓库 `fonts/` 留空，脚本检测到才注入）

## License

MIT
