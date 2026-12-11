"""回收站服务：删除的文件统一移动到各盘符根目录下的 .pcnas_trash。"""

import shutil
import time
from pathlib import Path

# 回收站目录名（位于每个盘符根目录下）
TRASH_DIR_NAME = ".pcnas_trash"


def move_to_trash(path: Path) -> Path:
    """把文件或文件夹移入所在磁盘的回收站，返回回收站内的新路径。

    命名规则：时间戳_原文件名；重名时追加序号，避免覆盖。
    """
    drive_root = Path(path.anchor)  # 例如 "H:\\"
    trash_dir = drive_root / TRASH_DIR_NAME
    trash_dir.mkdir(exist_ok=True)

    stamp = time.strftime("%Y%m%d-%H%M%S")
    candidate = trash_dir / f"{stamp}_{path.name}"
    counter = 1
    while candidate.exists():
        candidate = trash_dir / f"{stamp}_{counter}_{path.name}"
        counter += 1

    shutil.move(str(path), str(candidate))
    return candidate
