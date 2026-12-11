// 通用工具：文件大小/时间格式化、文件图标选择、错误提示转换。
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'api_client.dart';
import 'models.dart';

/// 把字节数格式化为易读字符串，例如 1.5 GB
String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  if (unit == 0) return '$bytes B';
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}

/// Unix 时间戳（秒）转为 yyyy-MM-dd HH:mm
String formatMtime(int seconds) {
  final dt = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
      '${two(dt.hour)}:${two(dt.minute)}';
}

// 常见扩展名集合（小写，不含点）
const imageExtensions = {
  'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'svg', 'ico',
};
const thumbableImageExtensions = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'};
const videoExtensions = {
  'mp4', 'mkv', 'mov', 'avi', 'wmv', 'flv', 'webm', 'ts', 'm4v',
};
const audioExtensions = {
  'mp3', 'flac', 'wav', 'aac', 'm4a', 'ogg', 'wma', 'ape',
};
const archiveExtensions = {'zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz', 'iso'};
const documentExtensions = {
  'txt', 'md', 'log', 'json', 'xml', 'yml', 'yaml', 'pdf',
  'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'csv',
};
const codeExtensions = {
  'py', 'dart', 'js', 'ts', 'java', 'c', 'cpp', 'h', 'cs',
  'go', 'rs', 'html', 'css', 'sql', 'sh', 'bat', 'ps1',
};

/// 是否为图片文件
bool isImageFile(FileEntry entry) =>
    !entry.isDir && imageExtensions.contains(entry.extension);

/// 是否为视频文件
bool isVideoFile(FileEntry entry) =>
    !entry.isDir && videoExtensions.contains(entry.extension);

/// 是否为音频文件
bool isAudioFile(FileEntry entry) =>
    !entry.isDir && audioExtensions.contains(entry.extension);

/// 是否支持服务端生成缩略图
bool hasThumbnail(FileEntry entry) =>
    !entry.isDir && thumbableImageExtensions.contains(entry.extension);

/// 内置文本阅读器支持的扩展名
const textExtensions = {'txt', 'md', 'markdown'};

/// 是否为可用内置阅读器打开的文本文件
bool isTextFile(FileEntry entry) =>
    !entry.isDir && textExtensions.contains(entry.extension);

/// 取路径最后一段作为显示名称
String pathName(String path) {
  final trimmed =
      path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  final idx = trimmed.lastIndexOf('/');
  return idx < 0 ? trimmed : trimmed.substring(idx + 1);
}

/// 解析扫码得到的文本为服务器地址（host:port）。
///
/// 支持 App 专用格式 pcnas://connect?host=..&port=.. 以及 http(s) 链接；
/// 无法识别时返回 null。
String? parsePairingAddress(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text);
  if (uri == null) return null;

  if (uri.scheme == 'pcnas') {
    final host = uri.queryParameters['host'] ?? uri.host;
    final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? 8848;
    if (host.isEmpty) return null;
    return '$host:$port';
  }
  if (uri.scheme == 'http' || uri.scheme == 'https') {
    if (uri.host.isEmpty) return null;
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }
  return null;
}

/// 根据扩展名选择文件图标
IconData fileIcon(FileEntry entry) {
  if (entry.isDir) return Icons.folder_rounded;

  final ext = entry.extension;
  if (imageExtensions.contains(ext)) return Icons.image_rounded;
  if (videoExtensions.contains(ext)) return Icons.movie_rounded;
  if (audioExtensions.contains(ext)) return Icons.audiotrack_rounded;
  if (archiveExtensions.contains(ext)) return Icons.folder_zip_rounded;
  if (ext == 'pdf') return Icons.picture_as_pdf_rounded;
  if (codeExtensions.contains(ext)) return Icons.code_rounded;
  if (documentExtensions.contains(ext)) return Icons.description_rounded;
  if (ext == 'exe' || ext == 'msi') return Icons.memory_rounded;
  return Icons.insert_drive_file_rounded;
}

/// 判断异常是否为"登录已过期"
bool isAuthExpired(Object error) {
  if (error is AuthExpiredException) return true;
  if (error is DioException) {
    return error.error is AuthExpiredException ||
        error.response?.statusCode == 401;
  }
  return false;
}

/// 把网络异常转换成适合展示的中文提示
String friendlyError(Object error) {
  if (isAuthExpired(error)) return '登录已过期，请重新连接';
  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return '连接超时：请确认电脑上服务已启动、手机与电脑连同一个 WiFi，'
            '并填写启动窗口里"手机访问"的地址';
      case DioExceptionType.connectionError:
        return '无法连接：请核对 IP 地址（用电脑以太网/WLAN 网卡的地址），'
            '并确认已在电脑上以管理员身份运行 allow_firewall.bat';
      case DioExceptionType.badResponse:
        final data = error.response?.data;
        if (data is Map && data['detail'] != null) {
          final detail = data['detail'].toString();
          // FastAPI 找不到路由时返回 Not Found，通常是服务端还在跑旧版本
          if (detail == 'Not Found') {
            return '服务端缺少该功能：请关闭电脑上的服务窗口，'
                '重新运行 start_server.bat 后再试';
          }
          return detail;
        }
        return '请求失败（HTTP ${error.response?.statusCode}）';
      case DioExceptionType.cancel:
        return '请求已取消';
      default:
        return '网络异常，请稍后重试';
    }
  }
  return error.toString();
}
