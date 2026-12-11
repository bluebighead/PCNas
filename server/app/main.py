"""FastAPI 应用入口：创建应用并注册全部路由。"""

import threading
from contextlib import asynccontextmanager

from fastapi import FastAPI

from . import __version__, discovery
from .config import get_config
from .routers import auth, files, media, pair, system


def _start_discovery(port: int) -> None:
    """在独立线程里注册 mDNS，避免阻塞事件循环（zeroconf 会检测到 EventLoopBlocked）。"""
    try:
        discovery.start(port)
    except Exception:
        pass


@asynccontextmanager
async def lifespan(_: FastAPI):
    """启动时发布 mDNS 服务供手机发现，退出时注销。"""
    threading.Thread(
        target=_start_discovery,
        args=(int(get_config()["port"]),),
        daemon=True,
    ).start()
    yield
    try:
        discovery.stop()
    except Exception:
        pass


app = FastAPI(
    title="PC-NAS 服务",
    version=__version__,
    description="把 Windows PC 变成局域网 NAS，供手机端访问。",
    lifespan=lifespan,
)

# 依次挂载五组路由
app.include_router(auth.router)
app.include_router(files.router)
app.include_router(media.router)
app.include_router(pair.router)
app.include_router(system.router)
