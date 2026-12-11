"""文件系统服务：盘符枚举与目录列表。"""

import os
from pathlib import Path

import psutil

from ..security import path_to_api


def list_drives() -> list[dict]:
    """枚举本机所有可用磁盘分区（带容量信息）。"""
    drives: list[dict] = []
    for part in psutil.disk_partitions(all=False):
        # 跳过光驱、无介质读卡器等设备
        if "cdrom" in part.opts or not part.fstype:
            continue
        try:
            usage = psutil.disk_usage(part.mountpoint)
        except OSError:
            continue
        name = part.device.rstrip("\\/")  # 例如 "C:"
        drives.append(
            {
                "name": name,
                "path": f"{name}/",  # 统一使用正斜杠格式
                "total": usage.total,
                "free": usage.free,
            }
        )
    # 按盘符字母排序
    drives.sort(key=lambda d: d["name"])
    return drives


def list_dir(path: Path) -> list[dict]:
    """列出目录下的所有文件与文件夹；文件夹排前面，名称升序。"""
    base = path_to_api(path).rstrip("/")  # 例如 "D:" 或 "D:/Photos"
    items: list[dict] = []

    with os.scandir(path) as entries:
        for entry in entries:
            # 隐藏上传过程中的临时文件，避免手机端看到半成品
            if entry.name.startswith(".pcnas_upload_"):
                continue
            try:
                is_dir = entry.is_dir()
                stat = entry.stat()
            except OSError:
                # 单个条目读不到（权限/文件被占用）时跳过，不影响整个列表
                continue
            items.append(
                {
                    "name": entry.name,
                    "path": f"{base}/{entry.name}",
                    "is_dir": is_dir,
                    "size": 0 if is_dir else stat.st_size,
                    "mtime": int(stat.st_mtime),
                }
            )

    items.sort(key=lambda i: (not i["is_dir"], i["name"].lower()))
    return items
