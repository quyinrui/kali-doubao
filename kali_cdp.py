#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
kali_cdp.py — 豆包（Wine）CDP 操作工具 v5
依赖：python3-websocket（apt install python3-websocket）

子命令：
  status            查看页面/端口状态
  body              打印当前页面文字
  shot [文件]        截图（默认 /tmp/doubao_shot.png）
  type "文字"        往输入框打字（Input.insertText，绕过 Wine 键盘限制）
  send              点发送
  ask "问题"         打字 + 发送 + 等待回复
  code "任务"        只要最后一个代码块的内容
  home              回首页（"新对话"）
  work              切到"工作"标签
  login             点"登录"，打开登录窗口
"""
import base64
import json
import os
import sys
import time
import urllib.request

HOST = os.environ.get("CDP_HOST", "127.0.0.1")
PORT = os.environ.get("CDP_PORT", "9222")
BASE = f"http://{HOST}:{PORT}"

try:
    import websocket  # websocket-client
except ImportError:
    sys.exit("缺少 python3-websocket：sudo apt install -y python3-websocket")


def http_json(path):
    with urllib.request.urlopen(BASE + path, timeout=8) as r:
        return json.load(r)


def pages():
    return [p for p in http_json("/json") if p.get("type") == "page"]


def chat_page():
    ps = pages()
    for p in ps:
        if "doubao-chat" in p["url"]:
            return p
    for p in ps:
        if "doubao-login" in p["url"]:
            return p
    return ps[0] if ps else None


class CDP:
    def __init__(self, page):
        self.ws = websocket.create_connection(page["webSocketDebuggerUrl"], timeout=60)
        self.ws.settimeout(20)
        self._id = 0

    def call(self, method, params=None, tries=80):
        self._id += 1
        mid = self._id
        self.ws.send(json.dumps({"id": mid, "method": method, "params": params or {}}))
        for _ in range(tries):
            try:
                msg = json.loads(self.ws.recv())
            except Exception:
                return {}
            if msg.get("id") == mid:
                return msg
        return {}

    def ev(self, expr):
        r = self.call("Runtime.evaluate", {"expression": expr, "returnByValue": True})
        return r.get("result", {}).get("result", {}).get("value")

    def click_xy(self, x, y):
        for t in ("mouseMoved", "mousePressed", "mouseReleased"):
            self.call("Input.dispatchMouseEvent",
                      {"type": t, "x": x, "y": y, "button": "left", "clickCount": 1})
            time.sleep(0.1)

    def click_text(self, text):
        rect = self.ev("""
        (() => {
          const nodes = [...document.querySelectorAll('*')].filter(
            n => n.children.length === 0 && (n.textContent || '').trim() === %s);
          const vis = nodes.map(n => n.getBoundingClientRect()).filter(r => r.width > 2 && r.height > 2);
          if (!vis.length) return null;
          const r = vis[vis.length - 1];
          return {x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2)};
        })()
        """ % json.dumps(text))
        if not rect:
            return "NOT_FOUND"
        self.click_xy(rect["x"], rect["y"])
        return "OK"

    def close(self):
        try:
            self.ws.close()
        except Exception:
            pass


def do_status():
    try:
        ver = http_json("/json/version")
    except Exception as e:
        print("✗ CDP 未就绪：%s" % e)
        return 1
    print("浏览器:", ver.get("Browser"))
    for p in pages():
        print(" -", p["url"][:90])
    return 0


def do_body():
    c = CDP(chat_page())
    txt = c.ev("document.body ? document.body.innerText : ''")
    c.close()
    print(txt or "(空)")
    return 0


def do_shot(path):
    c = CDP(chat_page())
    r = c.call("Page.captureScreenshot", {"format": "png"})
    c.close()
    data = r.get("result", {}).get("data", "")
    if not data:
        print("截图失败")
        return 1
    with open(path, "wb") as f:
        f.write(base64.b64decode(data))
    print("已保存", path, os.path.getsize(path), "B")
    return 0


def focus_editor(c):
    return c.ev("""
    (() => {
      const el = document.querySelector('div.tiptap.ProseMirror') || document.querySelector('[contenteditable=true]');
      if (!el) return 'NO_EDITOR';
      el.focus();
      return 'OK';
    })()
    """)


def do_type(text):
    c = CDP(chat_page())
    r = focus_editor(c)
    if r != "OK":
        c.close()
        print("找不到输入框:", r)
        return 1
    c.call("Input.insertText", {"text": text})
    time.sleep(0.5)
    got = c.ev("(document.querySelector('div.tiptap.ProseMirror')||{}).innerText")
    c.close()
    print("已输入:", got)
    return 0


def do_send():
    c = CDP(chat_page())
    r = c.ev("""
    (() => {
      const bs = [...document.querySelectorAll('button')];
      let b = bs.find(x => (x.className||'').toString().toLowerCase().includes('send')
                       || (x.getAttribute('aria-label')||'').includes('发送'));
      if (!b) b = bs.filter(x => { const r=x.getBoundingClientRect();
        return r.x > innerWidth-160 && r.y > innerHeight-220 && r.width>0; }).pop();
      if (!b) return 'NO_BTN';
      b.click(); return 'OK';
    })()
    """)
    c.close()
    print("发送:", r)
    return 0 if r == "OK" else 1


def do_ask(q):
    c = CDP(chat_page())
    if focus_editor(c) != "OK":
        c.close()
        print("找不到输入框")
        return 1
    c.call("Input.insertText", {"text": q})
    time.sleep(0.6)
    c.ev("""
    (() => {
      const bs = [...document.querySelectorAll('button')];
      let b = bs.find(x => (x.className||'').toString().toLowerCase().includes('send')
                       || (x.getAttribute('aria-label')||'').includes('发送'));
      if (!b) b = bs.filter(x => { const r=x.getBoundingClientRect();
        return r.x > innerWidth-160 && r.y > innerHeight-220 && r.width>0; }).pop();
      if (b) b.click();
    })()
    """)
    before = c.ev("document.body.innerText.length") or 0
    t0 = time.time()
    while time.time() - t0 < 90:
        time.sleep(3)
        txt = c.ev("document.body.innerText") or ""
        if len(txt) > before + 20:
            print(txt[-600:])
            c.close()
            return 0
    print("等待回复超时；当前文字：")
    print((c.ev("document.body.innerText") or "")[-400:])
    c.close()
    return 1


def clear_editor(c):
    c.call("Input.dispatchKeyEvent", {"type": "keyDown", "key": "a", "code": "KeyA",
                                      "windowsVirtualKeyCode": 65, "modifiers": 2})
    c.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": "a", "code": "KeyA",
                                      "windowsVirtualKeyCode": 65, "modifiers": 2})
    c.call("Input.dispatchKeyEvent", {"type": "keyDown", "key": "Backspace", "code": "Backspace",
                                      "windowsVirtualKeyCode": 8})
    c.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": "Backspace", "code": "Backspace",
                                      "windowsVirtualKeyCode": 8})
    time.sleep(0.3)


def press_enter(c):
    c.call("Input.dispatchKeyEvent", {"type": "rawKeyDown", "key": "Enter", "code": "Enter",
                                      "windowsVirtualKeyCode": 13})
    c.call("Input.dispatchKeyEvent", {"type": "char", "key": "Enter", "code": "Enter",
                                      "windowsVirtualKeyCode": 13, "text": "\r"})
    c.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": "Enter", "code": "Enter",
                                      "windowsVirtualKeyCode": 13})


def do_code(q):
    """让豆包输出一段 shell 代码，并只取回最后一个代码块的内容"""
    c = CDP(chat_page())
    if focus_editor(c) != "OK":
        c.close()
        print("NO_EDITOR")
        return 1
    clear_editor(c)
    c.call("Input.insertText", {"text": q})
    time.sleep(0.6)
    press_enter(c)
    before = c.ev("document.querySelectorAll('pre').length") or 0
    t0 = time.time()
    while time.time() - t0 < 120:
        time.sleep(3)
        n = c.ev("document.querySelectorAll('pre').length") or 0
        if n > before:
            time.sleep(1.5)
            code = c.ev("""
            (() => {
              const ps = [...document.querySelectorAll('pre')];
              if (!ps.length) return '';
              const el = ps[ps.length-1];
              const code = el.querySelector('code');
              return (code || el).innerText;
            })()
            """)
            c.close()
            print(code or "")
            return 0 if code else 1
    c.close()
    print("NO_CODE")
    return 1


def do_login():
    c = CDP(chat_page())
    r = c.click_text("登录")
    c.close()
    if r == "NOT_FOUND":
        print("没有找到“登录”按钮（可能已登录）")
        return 1
    time.sleep(6)
    for p in pages():
        if "doubao-login" in p["url"]:
            print("登录窗口已打开：", p["url"][:100])
            return 0
    print("已点击登录，登录页可能还在加载")
    return 0


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    cmd = sys.argv[1]
    if cmd == "status":
        return do_status()
    if cmd == "body":
        return do_body()
    if cmd == "shot":
        return do_shot(sys.argv[2] if len(sys.argv) > 2 else "/tmp/doubao_shot.png")
    if cmd == "type":
        return do_type(sys.argv[2] if len(sys.argv) > 2 else "")
    if cmd == "send":
        return do_send()
    if cmd == "ask":
        if len(sys.argv) < 3:
            print('用法: kali_cdp.py ask "问题"')
            return 1
        return do_ask(sys.argv[2])
    if cmd == "code":
        if len(sys.argv) < 3:
            print('用法: kali_cdp.py code "任务"')
            return 1
        return do_code(sys.argv[2])
    if cmd == "home":
        c = CDP(chat_page())
        print("回首页:", c.click_text("新对话"))
        c.close()
        return 0
    if cmd == "work":
        c = CDP(chat_page())
        print("切到工作:", c.click_text("工作"))
        time.sleep(3)
        print((c.ev("document.body.innerText") or "")[:200])
        c.close()
        return 0
    if cmd == "login":
        return do_login()
    print("未知子命令:", cmd)
    print(__doc__)
    return 1


if __name__ == "__main__":
    sys.exit(main())
