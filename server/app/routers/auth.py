"""鉴权路由：PIN 登录换取访问令牌。"""

import hmac

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel

from ..auth import create_token
from ..config import get_config

router = APIRouter(prefix="/api/auth", tags=["鉴权"])


class LoginBody(BaseModel):
    """登录请求体。"""

    pin: str


@router.post("/login")
def login(body: LoginBody):
    """校验 PIN 码，成功后签发访问令牌。"""
    cfg_pin = str(get_config()["pin"])
    # 使用 compare_digest 做常量时间比较，避免时序攻击
    if not hmac.compare_digest(body.pin.encode("utf-8"), cfg_pin.encode("utf-8")):
        raise HTTPException(status_code=401, detail="PIN 码错误")
    token, expires_at = create_token()
    return {"token": token, "expires_at": expires_at}
