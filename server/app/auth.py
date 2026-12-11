"""PIN 鉴权模块：令牌签发与校验。"""

import base64
import hashlib
import hmac
import json
import time

from fastapi import Header, HTTPException, Query

from .config import get_config


def _b64encode(data: bytes) -> str:
    """URL 安全的 Base64 编码（去掉补位符，方便放进请求头）。"""
    return base64.urlsafe_b64encode(data).decode().rstrip("=")


def _b64decode(text: str) -> bytes:
    """URL 安全的 Base64 解码（自动补齐补位符）。"""
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def _signing_key() -> bytes:
    """签名密钥 = HMAC(secret, pin)。

    把 PIN 参与签名意味着：修改 PIN 后，之前签发的所有 Token 立即失效。
    """
    cfg = get_config()
    return hmac.new(
        cfg["secret"].encode("utf-8"), cfg["pin"].encode("utf-8"), hashlib.sha256
    ).digest()


def create_token() -> tuple[str, int]:
    """签发访问令牌，返回 (token, 过期时间戳)。"""
    cfg = get_config()
    expires_at = int(time.time()) + int(cfg["token_expire_hours"]) * 3600
    payload = _b64encode(json.dumps({"exp": expires_at}).encode("utf-8"))
    signature = _b64encode(
        hmac.new(_signing_key(), payload.encode("utf-8"), hashlib.sha256).digest()
    )
    return f"{payload}.{signature}", expires_at


def verify_token(token: str) -> bool:
    """校验令牌签名与有效期。"""
    try:
        payload, signature = token.split(".", 1)
        expect = _b64encode(
            hmac.new(_signing_key(), payload.encode("utf-8"), hashlib.sha256).digest()
        )
        if not hmac.compare_digest(signature, expect):
            return False
        data = json.loads(_b64decode(payload))
        return int(data.get("exp", 0)) > time.time()
    except (ValueError, KeyError, TypeError, json.JSONDecodeError):
        return False


def require_token(
    authorization: str | None = Header(default=None),
    token: str | None = Query(default=None),
) -> None:
    """FastAPI 依赖：校验访问令牌。

    - 优先读取 Authorization: Bearer <token> 请求头
    - 也支持 ?token= 查询参数（视频流等无法自定义请求头的场景使用）
    """
    raw = token
    if not raw and authorization and authorization.lower().startswith("bearer "):
        raw = authorization[7:].strip()
    if not raw or not verify_token(raw):
        raise HTTPException(status_code=401, detail="未登录或登录已过期")
