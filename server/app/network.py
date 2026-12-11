"""网络工具：检测本机可供手机访问的局域网 IPv4 地址。"""

import socket

import psutil

# 虚拟网卡关键字：这些地址手机无法访问，不展示给用户
VIRTUAL_IF_KEYWORDS = (
    "vmware",
    "virtualbox",
    "vethernet",
    "hyper-v",
    "wsl",
    "tailscale",
    "zerotier",
    "vgate",
    "loopback",
    "bluetooth",
    "蓝牙",
    "本地连接",
)


def get_lan_addresses() -> list[tuple[str, str]]:
    """返回 [(网卡名, IPv4)]，只保留手机可访问的物理网卡地址。"""
    stats = psutil.net_if_stats()
    physical: list[tuple[str, str]] = []
    fallback: list[tuple[str, str]] = []

    for name, addrs in psutil.net_if_addrs().items():
        info = stats.get(name)
        if info is not None and not info.isup:
            continue
        lowered = name.lower()
        is_virtual = any(keyword in lowered for keyword in VIRTUAL_IF_KEYWORDS)
        for addr in addrs:
            if addr.family != socket.AF_INET:
                continue
            ip = addr.address
            # 跳过回环地址与未分配地址（169.254.x.x）
            if ip.startswith("127.") or ip.startswith("169.254."):
                continue
            fallback.append((name, ip))
            if not is_virtual:
                physical.append((name, ip))

    # 优先展示物理网卡；一个都没有时退回全部可用地址
    return physical or fallback


def get_primary_ip() -> str | None:
    """取第一个可用的局域网 IP。"""
    addresses = get_lan_addresses()
    return addresses[0][1] if addresses else None
