"""mDNS 广播：把 PC-NAS 服务发布到局域网，供手机端自动发现。"""

import logging
import socket

from zeroconf import ServiceInfo, Zeroconf

from . import __version__
from .network import get_primary_ip

logger = logging.getLogger(__name__)

# 服务类型（手机端按此类型搜索）
SERVICE_TYPE = "_pcnas._tcp.local."

_zeroconf: Zeroconf | None = None
_info: ServiceInfo | None = None


def start(port: int) -> bool:
    """发布 mDNS 服务；成功返回 True，失败返回 False（不影响主服务）。"""
    global _zeroconf, _info

    if _zeroconf is not None:
        return True

    ip = get_primary_ip()
    if not ip:
        logger.warning("未找到局域网地址，跳过 mDNS 广播")
        return False

    try:
        hostname = socket.gethostname()
    except OSError:
        hostname = "PC-NAS"
    # 主机名只保留 ASCII 字母数字与 - _，避免 mDNS 名称非法
    safe_host = "".join(
        ch for ch in hostname if ch.isascii() and (ch.isalnum() or ch in "-_")
    ) or "pcnas"

    try:
        info = ServiceInfo(
            SERVICE_TYPE,
            f"PC-NAS ({safe_host}).{SERVICE_TYPE}",
            addresses=[socket.inet_aton(ip)],
            port=port,
            properties={"version": __version__, "name": safe_host},
            server=f"{safe_host}.local.",
        )
        zeroconf = Zeroconf()
        zeroconf.register_service(info)
    except Exception as e:  # mDNS 失败不能影响文件服务
        logger.warning("mDNS 广播启动失败：%r", e)
        return False

    _zeroconf, _info = zeroconf, info
    return True


def stop() -> None:
    """停止广播并释放资源。"""
    global _zeroconf, _info

    zeroconf, info = _zeroconf, _info
    _zeroconf, _info = None, None
    if zeroconf is None:
        return

    try:
        if info is not None:
            zeroconf.unregister_service(info)
    except Exception:
        pass
    finally:
        try:
            zeroconf.close()
        except Exception:
            pass
