"""系统路由：连通性检测与服务信息。"""

import socket

from fastapi import APIRouter, Depends

from .. import __version__
from ..auth import require_token
from ..config import get_config

router = APIRouter(prefix="/api", tags=["系统"])


@router.get("/ping")
def ping():
    """免登录的连通性检测，手机连接页用它确认地址是否正确。"""
    cfg = get_config()
    return {
        "ok": True,
        "name": socket.gethostname(),
        "version": __version__,
        "port": cfg["port"],
    }


@router.get("/system/info")
def system_info(_: None = Depends(require_token)):
    """需要登录的服务信息。"""
    cfg = get_config()
    return {
        "name": socket.gethostname(),
        "version": __version__,
        "host": cfg["host"],
        "port": cfg["port"],
    }
