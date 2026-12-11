"""配置模块：负责 config.json 的读取、默认值补全与首次生成。"""

import json
import secrets
import sys
from pathlib import Path

# server/ 目录；PyInstaller 打包后改为 exe 所在目录
if getattr(sys, "frozen", False):
    BASE_DIR = Path(sys.executable).resolve().parent
else:
    BASE_DIR = Path(__file__).resolve().parent.parent
CONFIG_FILE = BASE_DIR / "config.json"

# 默认配置：首次启动时自动生成 config.json
DEFAULT_CONFIG = {
    "host": "0.0.0.0",          # 监听所有网卡，手机才能通过局域网访问
    "port": 8848,               # 服务端口
    "pin": "123456",            # 手机连接时输入的 PIN 码，请按需修改
    "token_expire_hours": 168,  # 登录令牌有效期（小时），默认 7 天
    "excluded_paths": [         # 禁止手机访问的目录（可自行增删）
        "C:/Windows",
        "C:/Program Files",
        "C:/Program Files (x86)",
        "C:/ProgramData",
        "C:/Recovery",
    ],
    "secret": "",               # 令牌签名密钥，首次启动自动生成，请勿外泄
}

# 进程内配置缓存，避免每次请求都读文件
_config_cache: dict | None = None


def _build_default() -> dict:
    """构造一份包含随机密钥的默认配置。"""
    cfg = dict(DEFAULT_CONFIG)
    cfg["excluded_paths"] = list(DEFAULT_CONFIG["excluded_paths"])
    cfg["secret"] = secrets.token_hex(32)
    return cfg


def load_config() -> dict:
    """读取 config.json；文件不存在时生成默认配置，缺失字段自动补齐。"""
    user_cfg: dict = {}
    if CONFIG_FILE.exists():
        try:
            user_cfg = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            # 配置损坏时退回默认值，保证服务能正常启动
            user_cfg = {}

    cfg = _build_default()
    cfg.update({k: v for k, v in user_cfg.items() if k in DEFAULT_CONFIG})
    if not cfg["secret"]:
        cfg["secret"] = secrets.token_hex(32)

    # 回写配置文件，方便用户直接查看和修改
    CONFIG_FILE.write_text(
        json.dumps(cfg, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    return cfg


def get_config() -> dict:
    """获取配置（进程内缓存）。"""
    global _config_cache
    if _config_cache is None:
        _config_cache = load_config()
    return _config_cache
