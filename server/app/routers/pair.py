"""配对路由：电脑浏览器打开首页即可看到二维码，手机 App 扫码填入地址。"""

import io

import segno
from fastapi import APIRouter
from fastapi.responses import HTMLResponse, Response

from .. import __version__
from ..config import get_config
from ..network import get_primary_ip

router = APIRouter(tags=["配对"])

# 页面模板：用占位符替换，避免 f-string 与 CSS 大括号冲突
_PAGE_TEMPLATE = """<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>PC-NAS 配对</title>
<style>
  body {
    margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
    background: #f7f7f8; color: #171717;
    font-family: -apple-system, "PingFang SC", "Microsoft YaHei", sans-serif;
  }
  .card {
    background: #fff; border-radius: 16px; padding: 32px 40px;
    box-shadow: 0 8px 32px rgba(0, 0, 0, .08); text-align: center; max-width: 420px; width: calc(100% - 48px);
    box-sizing: border-box;
  }
  .badge {
    display: inline-block; background: #e5fff2; color: #004d26;
    border-radius: 999px; padding: 2px 10px; font-size: 12px;
  }
  h1 { font-size: 22px; margin: 10px 0 4px; }
  .sub { color: #6b7280; font-size: 13px; margin-bottom: 20px; }
  img { width: 240px; height: 240px; image-rendering: pixelated; }
  .addr {
    font-family: Consolas, monospace; background: #f1f2f4; border-radius: 8px;
    padding: 8px 12px; margin: 14px 0 4px; font-size: 15px;
  }
  ol { text-align: left; color: #4b5563; font-size: 13px; line-height: 1.9; padding-left: 20px; margin: 16px 0 0; }
</style>
</head>
<body>
  <div class="card">
    <span class="badge">版本 __VERSION__</span>
    <h1>PC-NAS 配对</h1>
    <div class="sub">手机与电脑需连接同一个 WiFi / 局域网</div>
    <img src="/api/pair/qr.png" alt="配对二维码">
    <div class="addr">http://__IP__:__PORT__</div>
    <ol>
      <li>打开手机上的 PC-NAS App</li>
      <li>点「扫描二维码」并对准上方二维码</li>
      <li>输入电脑启动窗口显示的 PIN 码后连接</li>
    </ol>
  </div>
</body>
</html>
"""


def _server_address() -> tuple[str, int]:
    """返回 (局域网 IP, 端口)；没有局域网地址时回退回环地址。"""
    port = int(get_config()["port"])
    ip = get_primary_ip() or "127.0.0.1"
    return ip, port


@router.get("/", response_class=HTMLResponse)
def pairing_page():
    """浏览器访问根路径时展示配对二维码页面。"""
    ip, port = _server_address()
    html = (
        _PAGE_TEMPLATE.replace("__VERSION__", __version__)
        .replace("__IP__", ip)
        .replace("__PORT__", str(port))
    )
    return HTMLResponse(html)


@router.get("/api/pair/qr.png")
def pairing_qr():
    """生成配对二维码：pcnas://connect?host=<ip>&port=<port>。"""
    ip, port = _server_address()
    payload = f"pcnas://connect?host={ip}&port={port}"
    qr = segno.make(payload, error="m")
    buffer = io.BytesIO()
    qr.save(buffer, kind="png", scale=8, border=2)
    return Response(
        content=buffer.getvalue(),
        media_type="image/png",
        headers={"Cache-Control": "no-store"},
    )
