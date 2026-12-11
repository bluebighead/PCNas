# PC-NAS

把 Windows 电脑变成局域网 NAS，手机（Flutter Android App）在同一个 WiFi 下浏览、下载、上传文件，并在线播放图片/视频/音乐。

## 目录结构

```
PCNas/
├── server/                 # PC 端服务（Python 3.10+ / FastAPI）
│   ├── app/                # 服务代码（路由、鉴权、文件/媒体/配对/mDNS）
│   ├── run.py              # 控制台启动入口（打印地址与配对二维码）
│   ├── tray.py             # 托盘模式入口（隐藏窗口后台运行）
│   ├── config.json         # 首次启动自动生成：端口、PIN、排除目录
│   ├── start_server.bat    # 控制台启动
│   ├── start_tray.bat      # 托盘启动
│   ├── allow_firewall.bat  # 放行 8848 端口（需管理员）
│   ├── install_autostart.bat / uninstall_autostart.bat  # 开机自启
│   └── build_exe.bat       # PyInstaller 打包成单文件 exe
└── app/                    # 手机端（Flutter Android）
```

## 快速开始

### 1. 电脑端

首次运行先安装依赖（只需一次）：

```bat
cd server
python -m pip install -r requirements.txt
```

然后双击 `start_server.bat`，窗口会显示：

```
PC-NAS 服务已启动（版本 x.x.x）
手机访问 : http://192.168.31.14:8848   (以太网)
连接 PIN : 123456
<二维码>
```

如果手机连不上，右键「以管理员身份运行」`allow_firewall.bat`。

### 2. 手机端

安装 `app/build/app/outputs/flutter-apk/app-debug.apk`（或自行构建），打开 App 后三种连接方式任选：

1. **自动发现**：连接页会自动搜索局域网内的 PC-NAS，点设备即可填入地址
2. **扫码**：点「扫描电脑上的二维码」，扫启动窗口里的二维码，或扫电脑浏览器打开的配对页 `http://127.0.0.1:8848`
3. **手动**：输入启动窗口里的「手机访问」地址

然后输入 PIN（默认 `123456`）点连接。

## 功能

- 盘符/目录浏览、列表与网格视图、排序（名称/时间/大小/类型）
- 文件名递归搜索（当前目录下）
- 上传（多选、进度、同名覆盖/跳过）、新建文件夹、重命名、批量移动
- 删除进回收站（各盘根目录 `.pcnas_trash`，App 内不可见）
- 下载自动保存到手机 `Download` 目录（同名自动加序号），无需每次选择位置
- 传输记录中已完成下载可直接打开：文本/图片/音视频内置预览，APK 调起系统安装器
- 本机存储：在 App 内直接浏览手机文件（需授予"所有文件访问"权限），可打开图片/视频/音频/文本
- 图片缩略图、全屏看图（滑动/缩放）
- 视频 App 内播放：左右滑调进度、上下滑调亮度/音量、双击快进快退、长按 2 倍速、全屏、记忆播放进度
- 文本阅读器：TXT/Markdown 自动识别 UTF-8/GBK，可调字号行距、夜间模式、全文查找、记忆阅读位置
- 音频 App 内在线播放（可拖动进度、倍速）
- 收藏与最近访问、传输记录
- mDNS 自动发现、二维码配对、托盘运行、开机自启

## 配置 `server/config.json`

| 字段 | 说明 |
|---|---|
| `port` | 服务端口，默认 8848 |
| `pin` | 手机连接 PIN，修改后需重启服务（旧 Token 立即失效） |
| `excluded_paths` | 禁止手机访问的目录列表 |
| `token_expire_hours` | 登录有效期（小时），默认 168 |
| `secret` | Token 签名密钥，自动生成，勿外传 |

> 配置文件位置：用 `start_server.bat` / `start_tray.bat` 运行时是 `server\config.json`；
> 直接运行 `dist\PC-NAS.exe` 时是 `dist\config.json`（首次运行自动生成）。

## 常用脚本

| 脚本 | 作用 |
|---|---|
| `start_server.bat` | 控制台启动（能看到地址/二维码/日志） |
| `start_tray.bat` | 托盘模式启动（无窗口） |
| `install_autostart.bat` | 登录 Windows 后自动以托盘模式启动 |
| `uninstall_autostart.bat` | 取消开机自启 |
| `allow_firewall.bat` | 添加入站规则（管理员） |
| `build_exe.bat` | 打包 `dist\PC-NAS.exe`（配置文件放 exe 同目录） |

## 常见问题

- **手机连接超时**：确认手机与电脑同一 WiFi；地址用启动窗口里物理网卡（以太网/WLAN）的地址，不要用 VMware/虚拟网卡的 `192.168.x.1`；必要时运行 `allow_firewall.bat`。
- **提示 Not Found / 服务端缺少该功能**：电脑上跑的是旧服务进程。关闭服务窗口后重新运行 `start_server.bat`（启动窗口会显示版本号）。
- **视频无法播放**：取决于手机解码器，MP4/H.264 最稳，部分 MKV/AV1 不支持。
- **搜索不到结果**：搜索范围是当前目录的递归子目录；整盘搜索会被扫描上限截断。

## 开发

```bat
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

说明：本机 Flutter SDK 在 `E:\app\Flutter\flutter`（3.44.4），构建引擎构件建议加镜像环境变量：

```bat
set FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
```
