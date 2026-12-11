"""文件相关路由：浏览、下载、上传、新建、重命名、移动与回收站删除。"""

import os
import shutil
from pathlib import Path
from uuid import uuid4

import psutil
from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel

from ..auth import require_token
from ..security import is_path_allowed, path_to_api, resolve_path, validate_name
from ..services import fs, trash

# 单次搜索最多扫描的条目数，避免整盘搜索卡死
SEARCH_MAX_ENTRIES = 20000

# 本路由下所有接口都需要登录
router = APIRouter(
    prefix="/api/fs", tags=["文件"], dependencies=[Depends(require_token)]
)


class MkdirBody(BaseModel):
    """新建文件夹请求体。"""

    path: str  # 父目录
    name: str  # 新文件夹名称


class RenameBody(BaseModel):
    """重命名请求体。"""

    path: str  # 原路径
    new_name: str  # 新名称（不含路径）


class MoveBody(BaseModel):
    """批量移动请求体。"""

    paths: list[str]
    target: str  # 目标文件夹


class PathsBody(BaseModel):
    """批量操作（删除等）请求体。"""

    paths: list[str]


@router.get("/drives")
def get_drives():
    """列出本机所有可用磁盘分区。"""
    return {"drives": fs.list_drives()}


@router.get("/list")
def get_list(path: str = Query(..., description="带盘符的绝对路径，例如 D:/Photos")):
    """列出指定目录下的内容。"""
    target = resolve_path(path)

    if not target.exists():
        raise HTTPException(status_code=404, detail="路径不存在")
    if not target.is_dir():
        raise HTTPException(status_code=400, detail="目标不是文件夹")

    try:
        items = fs.list_dir(target)
    except PermissionError:
        raise HTTPException(status_code=403, detail="没有权限访问该目录")
    except OSError:
        raise HTTPException(status_code=500, detail="读取目录失败")

    # 盘符根目录（如 C:/）没有上级，parent 返回 null
    parent = path_to_api(target.parent) if target.parent != target else None
    return {"path": path_to_api(target), "parent": parent, "items": items}


@router.get("/download")
def download(path: str = Query(..., description="要下载的文件绝对路径")):
    """下载文件；Starlette FileResponse 原生支持 Range 请求。"""
    target = resolve_path(path)

    if not target.exists():
        raise HTTPException(status_code=404, detail="文件不存在")
    if not target.is_file():
        raise HTTPException(status_code=400, detail="只能下载文件")

    return FileResponse(
        target,
        filename=target.name,
        media_type="application/octet-stream",
    )


@router.post("/upload")
def upload(
    path: str = Query(..., description="目标文件夹"),
    overwrite: bool = Query(False, description="是否覆盖同名文件"),
    file: UploadFile = File(..., description="上传的文件"),
):
    """上传文件到指定文件夹。

    先写入临时文件再原子替换，避免下载方看到半成品；
    目标已存在同名文件且未允许覆盖时返回 409。
    """
    target_dir = resolve_path(path)
    if not target_dir.exists() or not target_dir.is_dir():
        raise HTTPException(status_code=404, detail="目标文件夹不存在")

    # 只保留文件名部分，防止客户端携带路径
    raw_name = (file.filename or "").replace("\\", "/").split("/")[-1]
    filename = validate_name(raw_name)
    dest = target_dir / filename

    if dest.exists():
        if dest.is_dir():
            raise HTTPException(status_code=409, detail="目标位置存在同名文件夹")
        if not overwrite:
            raise HTTPException(status_code=409, detail="同名文件已存在")

    # 剩余空间检查（拿不到文件大小时跳过）
    file_size = getattr(file, "size", None)
    try:
        free = psutil.disk_usage(str(target_dir)).free
        if file_size and free < file_size + 10 * 1024 * 1024:
            raise HTTPException(status_code=507, detail="磁盘剩余空间不足")
    except OSError:
        pass

    temp = target_dir / f".pcnas_upload_{uuid4().hex}.tmp"
    try:
        with open(temp, "wb") as out:
            shutil.copyfileobj(file.file, out)
        os.replace(temp, dest)
    except OSError as e:
        temp.unlink(missing_ok=True)
        raise HTTPException(status_code=500, detail=f"写入失败：{e}")
    finally:
        file.file.close()

    return {"path": path_to_api(dest), "size": dest.stat().st_size}


@router.post("/mkdir")
def make_dir(body: MkdirBody):
    """在指定目录下新建文件夹。"""
    parent = resolve_path(body.path)
    if not parent.exists() or not parent.is_dir():
        raise HTTPException(status_code=404, detail="父目录不存在")

    target = parent / validate_name(body.name)
    if target.exists():
        raise HTTPException(status_code=409, detail="同名文件或文件夹已存在")
    try:
        target.mkdir()
    except OSError as e:
        raise HTTPException(status_code=500, detail=f"创建失败：{e}")
    return {"path": path_to_api(target)}


@router.post("/rename")
def rename(body: RenameBody):
    """重命名文件或文件夹（只改名称，不改变所在目录）。"""
    source = resolve_path(body.path)
    if not source.exists():
        raise HTTPException(status_code=404, detail="路径不存在")
    if source.parent == source:
        raise HTTPException(status_code=400, detail="不能重命名盘符根目录")

    new_name = validate_name(body.new_name)
    if new_name == source.name:
        return {"path": path_to_api(source)}

    dest = source.parent / new_name
    if dest.exists():
        raise HTTPException(status_code=409, detail="同名文件或文件夹已存在")
    try:
        source.rename(dest)
    except OSError as e:
        raise HTTPException(status_code=500, detail=f"重命名失败：{e}")
    return {"path": path_to_api(dest)}


@router.post("/move")
def move_items(body: MoveBody):
    """批量移动文件/文件夹到目标文件夹，逐项返回成败。"""
    target = resolve_path(body.target)
    if not target.exists() or not target.is_dir():
        raise HTTPException(status_code=404, detail="目标文件夹不存在")

    succeeded: list[str] = []
    failed: list[dict] = []

    for raw in body.paths:
        try:
            source = resolve_path(raw)
            if not source.exists():
                raise HTTPException(status_code=404, detail="源路径不存在")
            if source.parent == source:
                raise HTTPException(status_code=400, detail="不能移动盘符根目录")
            if source.is_dir() and (target == source or target.is_relative_to(source)):
                raise HTTPException(status_code=400, detail="不能移动到自身内部")
            if source.parent == target:
                # 已经在目标目录中，视为成功但不做任何操作
                succeeded.append(raw)
                continue

            dest = target / source.name
            if dest.exists():
                raise HTTPException(status_code=409, detail="目标位置已存在同名项目")
            shutil.move(str(source), str(dest))
            succeeded.append(raw)
        except HTTPException as e:
            failed.append({"path": raw, "error": e.detail})
        except OSError as e:
            failed.append({"path": raw, "error": f"移动失败：{e}"})

    return {"succeeded": succeeded, "failed": failed}


@router.post("/delete")
def delete_items(body: PathsBody):
    """批量删除：不真删，统一移动到所在磁盘的回收站。"""
    succeeded: list[str] = []
    failed: list[dict] = []

    for raw in body.paths:
        try:
            source = resolve_path(raw)
            if not source.exists():
                raise HTTPException(status_code=404, detail="路径不存在")
            if source.parent == source:
                raise HTTPException(status_code=400, detail="不能删除盘符根目录")
            trash.move_to_trash(source)
            succeeded.append(raw)
        except HTTPException as e:
            failed.append({"path": raw, "error": e.detail})
        except OSError as e:
            failed.append({"path": raw, "error": f"删除失败：{e}"})

    return {"succeeded": succeeded, "failed": failed}


@router.get("/search")
def search(
    q: str = Query(..., min_length=1, description="文件名关键字（不区分大小写）"),
    path: str = Query(..., description="搜索起始目录"),
    limit: int = Query(100, ge=1, le=500, description="最多返回条数"),
):
    """在指定目录下递归搜索文件名，返回匹配项及其所在目录。

    做了三重保护：跳过排除目录、不跟随符号链接/junction、限制扫描条目数。
    """
    root = resolve_path(path)
    if not root.exists() or not root.is_dir():
        raise HTTPException(status_code=404, detail="起始目录不存在")

    needle = q.strip().lower()
    if not needle:
        return {"query": q, "items": [], "truncated": False, "scanned": 0}

    items: list[dict] = []
    scanned = 0
    truncated = False
    stack = [root]

    while stack and not truncated:
        current = stack.pop()
        try:
            with os.scandir(current) as entries:
                for entry in entries:
                    scanned += 1
                    if scanned > SEARCH_MAX_ENTRIES:
                        truncated = True
                        break
                    # 跳过上传临时文件
                    if entry.name.startswith(".pcnas_upload_"):
                        continue
                    try:
                        is_dir = entry.is_dir()
                        stat = entry.stat()
                    except OSError:
                        continue

                    entry_path = Path(entry.path)
                    if needle in entry.name.lower():
                        items.append(
                            {
                                "name": entry.name,
                                "path": path_to_api(entry_path),
                                "parent": path_to_api(current),
                                "is_dir": is_dir,
                                "size": 0 if is_dir else stat.st_size,
                                "mtime": int(stat.st_mtime),
                            }
                        )
                        if len(items) >= limit:
                            truncated = True
                            break

                    # 只递归真实目录：跳过权限不足、排除目录、符号链接与 junction
                    if is_dir and is_path_allowed(entry_path):
                        try:
                            unsafe_link = entry.is_symlink() or (
                                hasattr(entry, "is_junction") and entry.is_junction()
                            )
                        except OSError:
                            unsafe_link = True
                        if not unsafe_link:
                            stack.append(entry_path)
        except (PermissionError, OSError):
            # 某个目录读不了就跳过，不影响整体搜索
            continue

    items.sort(key=lambda item: (not item["is_dir"], item["name"].lower()))
    return {"query": q, "items": items, "truncated": truncated, "scanned": scanned}
