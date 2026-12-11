// 数据模型：与 PC-NAS 服务端接口的 JSON 结构一一对应。

/// 服务器基本信息（/api/ping）
class ServerInfo {
  const ServerInfo({required this.name, required this.version});

  final String name;
  final String version;

  factory ServerInfo.fromJson(Map<String, dynamic> json) => ServerInfo(
        name: json['name'] as String? ?? '未知设备',
        version: json['version'] as String? ?? '',
      );
}

/// 磁盘分区（/api/fs/drives）
class DriveInfo {
  const DriveInfo({
    required this.name,
    required this.path,
    required this.total,
    required this.free,
  });

  final String name;
  final String path;
  final int total;
  final int free;

  factory DriveInfo.fromJson(Map<String, dynamic> json) => DriveInfo(
        name: json['name'] as String? ?? '',
        path: json['path'] as String? ?? '',
        total: (json['total'] as num?)?.toInt() ?? 0,
        free: (json['free'] as num?)?.toInt() ?? 0,
      );
}

/// 文件 / 文件夹条目（/api/fs/list 的 items 元素）
class FileEntry {
  const FileEntry({
    required this.name,
    required this.path,
    required this.isDir,
    required this.size,
    required this.mtime,
    this.parent,
  });

  final String name;
  final String path;
  final bool isDir;
  final int size;
  final int mtime;

  /// 所在目录（仅搜索结果携带）
  final String? parent;

  /// 小写扩展名（不含点），用于选择图标
  String get extension {
    final idx = name.lastIndexOf('.');
    if (idx <= 0 || idx == name.length - 1) return '';
    return name.substring(idx + 1).toLowerCase();
  }

  factory FileEntry.fromJson(Map<String, dynamic> json) => FileEntry(
        name: json['name'] as String? ?? '',
        path: json['path'] as String? ?? '',
        isDir: json['is_dir'] as bool? ?? false,
        size: (json['size'] as num?)?.toInt() ?? 0,
        mtime: (json['mtime'] as num?)?.toInt() ?? 0,
        parent: json['parent'] as String?,
      );
}

/// 文件名搜索结果（/api/fs/search）
class SearchResult {  const SearchResult({required this.items, required this.truncated});

  final List<FileEntry> items;

  /// 是否因为达到条数/扫描上限而截断
  final bool truncated;

  factory SearchResult.fromJson(Map<String, dynamic> json) => SearchResult(
        items: (json['items'] as List<dynamic>? ?? [])
            .map((e) => FileEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
        truncated: json['truncated'] as bool? ?? false,
      );
}

/// 文本文件内容（/api/media/text），服务端已按编码解码
class TextFile {
  const TextFile({
    required this.name,
    required this.content,
    required this.encoding,
    required this.truncated,
    required this.size,
  });

  final String name;
  final String content;

  /// 实际解码使用的编码（UTF-8 / UTF-16 / GB18030）
  final String encoding;

  /// 是否因超过 2MB 被截断
  final bool truncated;
  final int size;

  factory TextFile.fromJson(Map<String, dynamic> json) => TextFile(
        name: json['name'] as String? ?? '',
        content: json['content'] as String? ?? '',
        encoding: json['encoding'] as String? ?? 'UTF-8',
        truncated: json['truncated'] as bool? ?? false,
        size: (json['size'] as num?)?.toInt() ?? 0,
      );
}

/// 目录列表响应（/api/fs/list）
class DirListing {
  const DirListing({
    required this.path,
    required this.parent,
    required this.items,
  });

  final String path;
  final String? parent;
  final List<FileEntry> items;

  factory DirListing.fromJson(Map<String, dynamic> json) => DirListing(
        path: json['path'] as String? ?? '',
        parent: json['parent'] as String?,
        items: (json['items'] as List<dynamic>? ?? [])
            .map((e) => FileEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// 批量操作中的单个失败项
class BatchFailure {
  const BatchFailure({required this.path, required this.error});

  final String path;
  final String error;

  factory BatchFailure.fromJson(Map<String, dynamic> json) => BatchFailure(
        path: json['path'] as String? ?? '',
        error: json['error'] as String? ?? '未知错误',
      );
}

/// 批量操作结果（移动 / 删除）
class BatchResult {
  const BatchResult({required this.succeeded, required this.failed});

  final List<String> succeeded;
  final List<BatchFailure> failed;

  factory BatchResult.fromJson(Map<String, dynamic> json) => BatchResult(
        succeeded: (json['succeeded'] as List<dynamic>? ?? [])
            .map((e) => e as String)
            .toList(),
        failed: (json['failed'] as List<dynamic>? ?? [])
            .map((e) => BatchFailure.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
