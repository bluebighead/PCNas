"""托盘模式：后台运行 PC-NAS 服务，并在系统托盘显示图标与菜单。"""

import threading
import traceback
import webbrowser

import pystray
import uvicorn
from PIL import Image, ImageDraw
from pystray import MenuItem

from app.config import BASE_DIR, get_config
from app.main import app
from app.network import get_primary_ip

LOG_FILE = BASE_DIR / "tray.log"


def _log(message: str) -> None:
    """把运行信息/异常写入 tray.log，便于无窗口模式下排查。"""
    try:
        with open(LOG_FILE, "a", encoding="utf-8") as f:
            f.write(message + "\n")
    except OSError:
        pass


def _build_icon_image() -> Image.Image:
    """生成托盘图标：绿色圆角方块 + 深绿色 N 字样。"""
    image = Image.new("RGB", (64, 64), (15, 220, 120))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((2, 2, 62, 62), radius=14, fill=(15, 220, 120))
    draw.rectangle((18, 18, 25, 46), fill=(0, 77, 38))
    draw.rectangle((39, 18, 46, 46), fill=(0, 77, 38))
    draw.line((21, 20, 43, 44), fill=(0, 77, 38), width=6)
    return image


class _ServerThread(threading.Thread):
    """在后台线程里运行 uvicorn。"""

    def __init__(self, port: int) -> None:
        super().__init__(daemon=True)
        # 无窗口模式下 stdout/stderr 为 None，关闭 uvicorn 自带的控制台日志
        self.server = uvicorn.Server(
            uvicorn.Config(
                app,
                host="0.0.0.0",
                port=port,
                log_level="warning",
                log_config=None,
                access_log=False,
            )
        )

    def run(self) -> None:
        try:
            _log("服务线程启动")
            self.server.run()
            _log("服务线程结束")
        except Exception:
            _log("服务线程异常：\n" + traceback.format_exc())

    def stop(self) -> None:
        self.server.should_exit = True


def main() -> None:
    """启动服务并进入托盘事件循环。"""
    cfg = get_config()
    port = int(cfg["port"])
    ip = get_primary_ip() or "127.0.0.1"
    _log(f"托盘程序启动，端口 {port}，地址 {ip}")

    server_thread = _ServerThread(port)
    server_thread.start()

    def noop(icon=None, item=None) -> None:
        pass

    def open_pair_page(icon=None, item=None) -> None:
        webbrowser.open(f"http://127.0.0.1:{port}/")

    def quit_app(icon, item) -> None:
        server_thread.stop()
        icon.stop()

    try:
        menu = pystray.Menu(
            MenuItem("PC-NAS 运行中", noop, enabled=False),
            MenuItem(f"手机地址：http://{ip}:{port}", noop, enabled=False),
            MenuItem(f"PIN：{cfg['pin']}", noop, enabled=False),
            pystray.Menu.SEPARATOR,
            MenuItem("打开配对二维码页面", open_pair_page, default=True),
            pystray.Menu.SEPARATOR,
            MenuItem("退出", quit_app),
        )

        icon = pystray.Icon("PC-NAS", _build_icon_image(), "PC-NAS", menu)
        icon.run()
    except Exception:
        _log("托盘异常：\n" + traceback.format_exc())
        raise


if __name__ == "__main__":
    try:
        main()
    except Exception:
        _log("主程序异常：\n" + traceback.format_exc())
        raise
