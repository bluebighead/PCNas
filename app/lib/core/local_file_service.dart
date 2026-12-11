// 手机本地文件通道：保存到 Download 目录、申请文件访问权限。
import 'package:flutter/services.dart';

class LocalFileService {
  static const MethodChannel _channel = MethodChannel('pcnas/fileio');

  /// 手机共享存储根目录
  static const String storageRoot = '/storage/emulated/0';

  /// 系统下载目录
  static const String downloadsPath = '$storageRoot/Download';

  /// 是否已获得浏览手机文件所需的权限
  static Future<bool> hasStorageAccess() async {
    try {
      return await _channel.invokeMethod<bool>('hasStorageAccess') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return true;
    }
  }

  /// 跳转系统授权（Android 11+ 为"所有文件访问"设置页）
  static Future<void> requestStorageAccess() async {
    try {
      await _channel.invokeMethod<void>('requestStorageAccess');
    } on PlatformException {
      // 授权失败时由页面下次刷新再判断
    }
  }

  /// 把临时文件自动保存到公共 Download 目录，返回实际文件名（重名会自动加序号）
  ///
  /// [targetDir] 为空时走系统 Download（Android 10+ 无需权限）；
  /// 指定目录时直接写入该路径（需要文件访问权限）。
  static Future<String> saveToDownloads({
    required String sourcePath,
    required String fileName,
    String? targetDir,
  }) async {
    if (targetDir != null && targetDir.isNotEmpty) {
      final saved = await _channel.invokeMethod<String>('saveToDirectory', {
        'sourcePath': sourcePath,
        'fileName': fileName,
        'targetDir': targetDir,
      });
      return saved ?? fileName;
    }

    final saved = await _channel.invokeMethod<String>('saveToDownloads', {
      'sourcePath': sourcePath,
      'fileName': fileName,
    });
    return saved ?? fileName;
  }

  /// 用系统应用打开本地文件（APK 会进入安装器）
  static Future<void> openLocalFile(String path) async {
    await _channel.invokeMethod<void>('openLocalFile', {'path': path});
  }
}
