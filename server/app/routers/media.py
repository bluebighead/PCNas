"""媒体路由：图片缩略图与音视频流式播放。

缩略图会缓存到 server/.thumb_cache，避免重复解码大图；
视频/音频通过 FileResponse 返回，天然支持 Range 拖动进度。
"""

import hashlib
import mimetypes

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import FileResponse
from PIL import Image, ImageOps

from ..auth import require_token
from ..config import BASE_DIR
from ..security import resolve_path

# 本路由下所有接口都需要登录（也支持 ?token= 查询参数，方便播放器直接访问）
router = APIRouter(
    prefix="/api/media", tags=["媒体"], dependencies=[Depends(require_token)]
)

# 缩略图缓存目录
THUMB_CACHE_DIR = BASE_DIR / ".thumb_cache"

# 支持生成缩略图的图片扩展名
IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp"}


@router.get("/thumb")
def thumbnail(
    path: str = Query(..., description="图片绝对路径"),
    size: int = Query(320, ge=64, le=1024, description="缩略图最大边长"),
):
    """生成（或读取缓存）图片缩略图，返回 JPEG。"""
    target = resolve_path(path)

    if not target.is_file():
        raise HTTPException(status_code=404, detail="图片不存在")
    if target.suffix.lower() not in IMAGE_EXTS:
        raise HTTPException(status_code=415, detail="该文件不是支持的图片格式")

    stat = target.stat()
    # 缓存键：路径 + 修改时间 + 大小 + 尺寸，图片变化后自动失效
    cache_key = hashlib.md5(
        f"{target}|{stat.st_mtime_ns}|{stat.st_size}|{size}".encode("utf-8")
    ).hexdigest()
    cache_file = THUMB_CACHE_DIR / f"{cache_key}.jpg"

    if not cache_file.exists():
        try:
            with Image.open(target) as raw:
                # 按 EXIF 方向摆正，再按最大边长缩放
                img = ImageOps.exif_transpose(raw)
                img.thumbnail((size, size))
                if img.mode != "RGB":
                    # 透明背景统一铺白，避免保存 JPEG 时报错
                    background = Image.new("RGB", img.size, (255, 255, 255))
                    if img.mode in ("RGBA", "LA", "P"):
                        rgba = img.convert("RGBA")
                        background.paste(rgba, mask=rgba.split()[-1])
                    else:
                        background = img.convert("RGB")
                    img = background
                THUMB_CACHE_DIR.mkdir(parents=True, exist_ok=True)
                img.save(cache_file, "JPEG", quality=85)
        except (OSError, ValueError):
            raise HTTPException(status_code=415, detail="无法生成缩略图")

    return FileResponse(
        cache_file,
        media_type="image/jpeg",
        headers={"Cache-Control": "public, max-age=86400"},
    )


@router.get("/stream")
def stream(path: str = Query(..., description="音视频文件绝对路径")):
    """流式返回媒体文件，支持 Range 请求（播放器拖动进度）。"""
    target = resolve_path(path)

    if not target.is_file():
        raise HTTPException(status_code=404, detail="文件不存在")

    media_type, _ = mimetypes.guess_type(str(target))
    return FileResponse(
        target,
        media_type=media_type or "application/octet-stream",
        headers={"Cache-Control": "public, max-age=3600"},
    )


# 阅读接口单次最多读取的字节数，防止超大文件拖垮手机
TEXT_MAX_BYTES = 2 * 1024 * 1024


def _decode_text(raw: bytes, truncated: bool) -> tuple[str, str]:
    """按 BOM / UTF-8 / GB18030 顺序解码，返回 (文本, 编码名)。"""
    # 带 BOM 的 UTF-16 优先
    if raw.startswith((b"\xff\xfe", b"\xfe\xff")):
        try:
            return raw.decode("utf-16"), "UTF-16"
        except UnicodeDecodeError:
            pass

    try:
        return raw.decode("utf-8-sig"), "UTF-8"
    except UnicodeDecodeError:
        pass

    # 截断可能切在多字节字符中间：先用前 64KB 判断是否为 UTF-8
    sample = raw[:65536]
    try:
        sample.decode("utf-8-sig")
        errors = "ignore" if truncated else "replace"
        return raw.decode("utf-8", errors=errors), "UTF-8"
    except UnicodeDecodeError:
        pass

    try:
        # GB18030 兼容 GBK/GB2312，覆盖常见中文老文件
        return raw.decode("gb18030"), "GB18030"
    except UnicodeDecodeError:
        errors = "ignore" if truncated else "replace"
        return raw.decode("utf-8", errors=errors), "UTF-8"


@router.get("/text")
def read_text(path: str = Query(..., description="文本文件绝对路径")):
    """读取文本内容（最多 2MB），自动识别 UTF-8/GBK 编码，供手机内置阅读器使用。"""
    target = resolve_path(path)

    if not target.is_file():
        raise HTTPException(status_code=404, detail="文件不存在")

    size = target.stat().st_size
    truncated = size > TEXT_MAX_BYTES
    with target.open("rb") as f:
        raw = f.read(TEXT_MAX_BYTES)

    content, encoding = _decode_text(raw, truncated)
    return {
        "name": target.name,
        "content": content,
        "encoding": encoding,
        "truncated": truncated,
        "size": size,
    }
