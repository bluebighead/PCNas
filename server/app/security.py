"""路径安全模块：统一路径格式，并拦截越权与系统目录访问。"""

import re
from pathlib import Path

from fastapi import HTTPException

from .config import get_config

# 任意盘符下都禁止访问的系统目录名（统一小写比较）
PROTECTED_NAMES = {
    "$recycle.bin",
    "system volume information",
    "recovery",
    ".pcnas_trash",  # 本服务的回收站目录，不允许手机端直接浏览/操作
}

# 只接受 "盘符:/" 或 "盘符:\" 开头的绝对路径，拒绝相对路径与 UNC 网络路径
_DRIVE_PATH_RE = re.compile(r"^[A-Za-z]:[\\/]")

# Windows 文件名中不允许出现的字符
_INVALID_NAME_CHARS = set('<>:"/\\|?*')


# 排除目录缓存（配置进程内不变，避免搜索时重复解析）
_excluded_cache: list[Path] | None = None


def _excluded_paths() -> list[Path]:
    """把配置中的排除目录转换成规范化后的 Path 列表（带缓存）。"""
    global _excluded_cache
    if _excluded_cache is not None:
        return _excluded_cache

    result = []
    for raw in get_config()["excluded_paths"]:
        try:
            result.append(Path(raw).resolve(strict=False))
        except OSError:
            continue
    _excluded_cache = result
    return result


def is_path_allowed(path: Path) -> bool:
    """判断已规范化的路径是否允许访问（拦截系统目录与配置的排除目录）。"""
    if any(part.lower() in PROTECTED_NAMES for part in path.parts):
        return False
    for excluded in _excluded_paths():
        if path == excluded or excluded in path.parents:
            return False
    return True


def resolve_path(raw: str) -> Path:
    """校验并返回规范化后的绝对路径，不合法时抛出 400/403。"""

    if not raw or not _DRIVE_PATH_RE.match(raw):
        raise HTTPException(
            status_code=400,
            detail="路径必须是以盘符开头的绝对路径，例如 D:/Photos",
        )

    try:
        resolved = Path(raw).resolve(strict=False)
    except OSError:
        raise HTTPException(status_code=400, detail="路径格式无效")

    # 统一拦截系统目录与配置的排除目录
    if not is_path_allowed(resolved):
        raise HTTPException(status_code=403, detail="该目录不允许访问")

    return resolved


def path_to_api(path: Path) -> str:
    """把本地路径转换成接口使用的正斜杠格式，例如 D:/Photos。"""
    return str(path).replace("\\", "/")


def validate_name(name: str) -> str:
    """校验并返回合法的文件/文件夹名称，不合法时抛出 400。"""
    name = (name or "").strip()
    if not name or name in {".", ".."}:
        raise HTTPException(status_code=400, detail="名称不能为空")
    if len(name) > 255:
        raise HTTPException(status_code=400, detail="名称过长")
    if any(ch in _INVALID_NAME_CHARS for ch in name):
        raise HTTPException(
            status_code=400, detail='名称不能包含 < > : " / \\ | ? * 等字符'
        )
    if name.endswith(".") or name.endswith(" "):
        raise HTTPException(status_code=400, detail="名称不能以空格或点结尾")
    return name
