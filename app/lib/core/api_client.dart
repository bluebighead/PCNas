// HTTP 客户端：封装与 PC-NAS 服务端的全部接口调用。
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'models.dart';

/// 登录已过期异常：界面收到后应引导用户重新连接
class AuthExpiredException implements Exception {}

/// 上传目标已存在同名文件
class FileExistsException implements Exception {
  FileExistsException(this.fileName);

  final String fileName;
}

class ApiClient {
  ApiClient({required String baseUrl, String? token})
      : _baseUrl = baseUrl,
        _token = token,
        _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 60),
          ),
        ) {
    if (token != null && token.isNotEmpty) {
      _dio.options.headers['Authorization'] = 'Bearer $token';
    }
    // 把 401 统一转换成"登录过期"异常，方便界面拦截
    _dio.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) {
          if (error.response?.statusCode == 401) {
            handler.reject(
              DioException(
                requestOptions: error.requestOptions,
                error: AuthExpiredException(),
              ),
            );
          } else {
            handler.next(error);
          }
        },
      ),
    );
  }

  final Dio _dio;
  final String _baseUrl;
  final String? _token;

  /// 生成缩略图地址（带访问令牌，可直接交给 Image.network）
  String thumbUrl(String path, {int size = 320}) {
    return _buildMediaUrl('/api/media/thumb', {'path': path, 'size': '$size'});
  }

  /// 生成媒体流地址（带访问令牌，供视频/音频/图片原图使用）
  String streamUrl(String path) {
    return _buildMediaUrl('/api/media/stream', {'path': path});
  }

  /// 拼接带令牌的完整地址
  String _buildMediaUrl(String endpoint, Map<String, String> query) {
    final token = _token;
    final params = <String, String>{
      ...query,
      if (token != null && token.isNotEmpty) 'token': token,
    };
    return Uri.parse(_baseUrl)
        .replace(path: endpoint, queryParameters: params)
        .toString();
  }

  /// 免登录连通性检测，返回服务器信息
  Future<ServerInfo> ping() async {
    final resp = await _dio.get('/api/ping');
    return ServerInfo.fromJson(resp.data as Map<String, dynamic>);
  }

  /// PIN 登录，返回访问令牌
  Future<String> login(String pin) async {
    final resp = await _dio.post('/api/auth/login', data: {'pin': pin});
    return (resp.data as Map<String, dynamic>)['token'] as String;
  }

  /// 获取磁盘分区列表
  Future<List<DriveInfo>> getDrives() async {
    final resp = await _dio.get('/api/fs/drives');
    final list = (resp.data as Map<String, dynamic>)['drives'] as List<dynamic>;
    return list
        .map((e) => DriveInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// 获取目录内容
  Future<DirListing> listDir(String path) async {
    final resp = await _dio.get(
      '/api/fs/list',
      queryParameters: {'path': path},
    );
    return DirListing.fromJson(resp.data as Map<String, dynamic>);
  }

  /// 下载文件到本地路径，onProgress 用于驱动进度条
  Future<void> downloadFile(
    String remotePath,
    String savePath, {
    void Function(int received, int total)? onProgress,
  }) async {
    await _dio.download(
      '/api/fs/download',
      savePath,
      queryParameters: {'path': remotePath},
      onReceiveProgress: onProgress,
      deleteOnError: true,
    );
  }

  /// 读取文本文件内容（服务端自动识别 UTF-8/GBK）
  Future<TextFile> fetchText(String path) async {
    final resp = await _dio.get(
      '/api/media/text',
      queryParameters: {'path': path},
    );
    return TextFile.fromJson(resp.data as Map<String, dynamic>);
  }

  /// 在指定目录下递归搜索文件名
  Future<SearchResult> searchFiles(
    String rootPath,
    String query, {
    int limit = 100,
  }) async {
    final resp = await _dio.get(
      '/api/fs/search',
      queryParameters: {'path': rootPath, 'q': query, 'limit': limit},
    );
    return SearchResult.fromJson(resp.data as Map<String, dynamic>);
  }

  /// 在指定目录下新建文件夹
  Future<void> mkdir(String parentPath, String name) async {
    await _dio.post('/api/fs/mkdir', data: {'path': parentPath, 'name': name});
  }

  /// 重命名文件/文件夹，返回新路径
  Future<String> rename(String path, String newName) async {
    final resp = await _dio.post(
      '/api/fs/rename',
      data: {'path': path, 'new_name': newName},
    );
    return (resp.data as Map<String, dynamic>)['path'] as String;
  }

  /// 批量移动文件/文件夹到目标目录
  Future<BatchResult> moveItems(List<String> paths, String target) async {
    final resp = await _dio.post(
      '/api/fs/move',
      data: {'paths': paths, 'target': target},
    );
    return BatchResult.fromJson(resp.data as Map<String, dynamic>);
  }

  /// 批量删除（服务端会移入回收站）
  Future<BatchResult> deleteItems(List<String> paths) async {
    final resp = await _dio.post('/api/fs/delete', data: {'paths': paths});
    return BatchResult.fromJson(resp.data as Map<String, dynamic>);
  }

  /// 上传文件到指定文件夹。
  ///
  /// 文件来源三选一：本地路径 [localPath]、字节流 [streamBuilder]+[streamLength]
  /// （Android SAF 常见）、内存字节 [bytes]。
  /// 目标已存在同名文件时抛出 [FileExistsException]。
  Future<void> uploadFile(
    String dirPath, {
    required String fileName,
    String? localPath,
    Stream<List<int>> Function()? streamBuilder,
    int? streamLength,
    Uint8List? bytes,
    bool overwrite = false,
    void Function(int sent, int total)? onProgress,
  }) async {
    MultipartFile part;
    if (localPath != null) {
      part = await MultipartFile.fromFile(localPath, filename: fileName);
    } else if (streamBuilder != null && streamLength != null) {
      part = MultipartFile.fromStream(
        streamBuilder,
        streamLength,
        filename: fileName,
      );
    } else if (bytes != null) {
      part = MultipartFile.fromBytes(bytes, filename: fileName);
    } else {
      throw ArgumentError('缺少可上传的文件内容');
    }

    final form = FormData.fromMap({'file': part});
    try {
      await _dio.post(
        '/api/fs/upload',
        queryParameters: {'path': dirPath, 'overwrite': overwrite},
        data: form,
        onSendProgress: onProgress,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 409) {
        throw FileExistsException(fileName);
      }
      rethrow;
    }
  }
}
