// 本机文件浏览：在 App 内直接查看手机存储（需授予文件访问权限）。
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/home_navigation.dart';
import '../../core/local_file_service.dart';
import '../../core/models.dart';
import '../../core/utils.dart';
import '../viewer/local_image_viewer_page.dart';
import '../viewer/media_player_page.dart';
import '../viewer/text_reader_page.dart';

/// 本地目录中的一个条目
class _LocalEntry {
  const _LocalEntry({
    required this.name,
    required this.path,
    required this.isDir,
    required this.size,
    required this.modified,
  });

  final String name;
  final String path;
  final bool isDir;
  final int size;
  final DateTime? modified;
}

class LocalBrowserPage extends StatefulWidget {
  const LocalBrowserPage({super.key, this.initialPath, this.folderPickMode = false});

  /// 初始目录；为空时从手机存储根目录开始
  final String? initialPath;

  /// 选择文件夹模式：底部显示"使用当前文件夹"，选中后返回路径
  final bool folderPickMode;

  @override
  State<LocalBrowserPage> createState() => _LocalBrowserPageState();
}

class _LocalBrowserPageState extends State<LocalBrowserPage>
    with WidgetsBindingObserver {
  late Directory _dir;
  List<_LocalEntry> _entries = const [];
  bool _loading = true;
  String? _error;
  bool _hasAccess = false;

  bool get _isRoot => _dir.path == LocalFileService.storageRoot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dir = Directory(widget.initialPath ?? LocalFileService.storageRoot);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 从系统设置授权返回后自动刷新
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_hasAccess) {
      _load();
    }
  }

  /// 读取当前目录内容
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (Platform.isAndroid) {
        _hasAccess = await LocalFileService.hasStorageAccess();
        if (!_hasAccess) {
          if (mounted) setState(() => _loading = false);
          return;
        }
      } else {
        _hasAccess = true;
      }

      final entries = <_LocalEntry>[];
      await for (final entity in _dir.list(followLinks: false)) {
        try {
          final stat = await entity.stat();
          entries.add(
            _LocalEntry(
              name: pathName(entity.path),
              path: entity.path,
              isDir: entity is Directory,
              size: stat.size,
              modified: stat.modified,
            ),
          );
        } catch (_) {
          // 个别文件无权限时跳过
        }
      }
      entries.sort((a, b) {
        if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } on FileSystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '无法读取该目录：${e.message}';
        _loading = false;
      });
    }
  }

  /// 把本地条目转成通用 FileEntry，方便复用类型判断
  FileEntry _toFileEntry(_LocalEntry item) => FileEntry(
        name: item.name,
        path: item.path,
        isDir: item.isDir,
        size: item.size,
        mtime: item.modified?.millisecondsSinceEpoch ?? 0,
      );

  /// 打开文件：图片/音视频/文本走内置预览，其他提示不支持
  void _openFile(_LocalEntry item) {
    final entry = _toFileEntry(item);

    if (isImageFile(entry)) {
      final images = _entries
          .where((e) => !e.isDir)
          .map(_toFileEntry)
          .where(isImageFile)
          .toList();
      final index = images.indexWhere((e) => e.path == entry.path);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LocalImageViewerPage(
            images: images,
            initialIndex: index < 0 ? 0 : index,
          ),
        ),
      );
      return;
    }
    if (isVideoFile(entry) || isAudioFile(entry)) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MediaPlayerPage(
            entry: entry,
            isVideo: isVideoFile(entry),
            localFile: true,
          ),
        ),
      );
      return;
    }
    if (isTextFile(entry)) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TextReaderPage(entry: entry, localFile: true),
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('该类型暂不支持在 App 内预览')),
    );
  }

  /// 回到手机存储根目录（关闭中间的层级页面）
  void _goStorageRoot() {
    if (_isRoot) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LocalBrowserPage()),
      (route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_isRoot ? '手机存储' : pathName(_dir.path)),
        actions: [
          // 在子目录时提供回到存储根目录的入口
          if (!_isRoot)
            IconButton(
              tooltip: '存储根目录',
              icon: const Icon(Icons.storage_rounded),
              onPressed: _goStorageRoot,
            ),
          IconButton(
            tooltip: '回到主页',
            icon: const Icon(Icons.home_rounded),
            onPressed: () => goHome(context),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'download') {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const LocalBrowserPage(
                      initialPath: LocalFileService.downloadsPath,
                    ),
                  ),
                );
              } else if (value == 'refresh') {
                _load();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'download',
                child: Row(
                  children: [
                    Icon(Icons.download_rounded),
                    SizedBox(width: 8),
                    Text('打开 Download 目录'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'refresh',
                child: Row(
                  children: [
                    Icon(Icons.refresh_rounded),
                    SizedBox(width: 8),
                    Text('刷新'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _buildBody(theme),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        color: theme.colorScheme.surfaceContainerLow,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _dir.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (widget.folderPickMode) ...[
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(_dir.path),
                  child: const Text('使用当前文件夹'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (!_hasAccess && !_loading) {
      return _buildPermissionView(theme);
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (_entries.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 140),
            Icon(Icons.folder_open_rounded, size: 56, color: Colors.grey),
            SizedBox(height: 12),
            Center(child: Text('这个文件夹是空的')),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _entries.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, indent: 72, endIndent: 16),
        itemBuilder: (context, index) {
          final item = _entries[index];
          final entry = _toFileEntry(item);
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: Icon(
              fileIcon(entry),
              size: 26,
              color: item.isDir
                  ? Colors.amber.shade800
                  : theme.colorScheme.onSurfaceVariant,
            ),
            title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              item.isDir
                  ? '文件夹'
                  : '${_formatSize(item.size)} · ${_formatDate(item.modified)}',
              style: theme.textTheme.bodySmall,
            ),
            trailing: item.isDir
                ? const Icon(Icons.chevron_right_rounded)
                : null,
            onTap: () {
              if (item.isDir) {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LocalBrowserPage(initialPath: item.path),
                  ),
                );
              } else if (widget.folderPickMode) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('请选择文件夹，或点底部「使用当前文件夹」')),
                );
              } else {
                _openFile(item);
              }
            },
          );
        },
      ),
    );
  }

  /// 未授权时的引导界面
  Widget _buildPermissionView(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_off_rounded,
                size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: 16),
            const Text(
              '需要"所有文件访问"权限才能浏览手机文件',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '授权后可在 App 内直接查看 Download、相册等目录',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: LocalFileService.requestStorageAccess,
              icon: const Icon(Icons.settings_rounded),
              label: const Text('去授权'),
            ),
            TextButton(onPressed: _load, child: const Text('已授权，刷新')),
          ],
        ),
      ),
    );
  }

  /// 字节数转可读大小
  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  /// 日期显示：yyyy-MM-dd HH:mm
  String _formatDate(DateTime? time) {
    if (time == null) return '';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
  }
}
