"""启动脚本：读取配置、打印访问地址与配对二维码，然后启动 uvicorn。"""

import uvicorn

from app import __version__
from app.config import get_config
from app.main import app
from app.network import get_lan_addresses


def _print_pairing_qr(ip: str, port: int) -> None:
    """在控制台打印配对二维码，手机 App 扫码即可自动填入地址。"""
    try:
        import segno
    except ImportError:
        return

    url = f"pcnas://connect?host={ip}&port={port}"
    try:
        qr = segno.make(url, error="m")
        print(qr.terminal(compact=True))
        print("  手机 App 扫描上方二维码可自动填入地址")
    except Exception:
        # 控制台不支持二维码时忽略，不影响启动
        return


def main() -> None:
    """打印启动信息并运行服务。"""
    cfg = get_config()
    port = int(cfg["port"])
    addresses = get_lan_addresses()

    print("=" * 56)
    print(f"  PC-NAS 服务已启动（版本 {__version__}）")
    print(f"  本机访问 : http://127.0.0.1:{port}")
    if addresses:
        for name, ip in addresses:
            print(f"  手机访问 : http://{ip}:{port}   ({name})")
    else:
        print("  手机访问 : 未检测到局域网地址，请检查网络连接")
    print(f"  连接 PIN : {cfg['pin']}")
    print("  提示：手机需连接同一个 WiFi/局域网；"
          "连不上请以管理员身份运行 allow_firewall.bat")
    print("=" * 56)

    if addresses:
        _print_pairing_qr(addresses[0][1], port)

    uvicorn.run(app, host=str(cfg["host"]), port=port, log_level="info")


if __name__ == "__main__":
    main()
