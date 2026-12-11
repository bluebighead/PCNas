// 文件浏览页：浏览/下载、上传、新建文件夹、多选重命名/移动/删除。
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';
import '../../core/local_file_service.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/transfer_center.dart';
import '../../core/utils.dart';
import '../local/local_browser_page.dart';
import '../search/search_page.dart';
import '../settings/settings_page.dart';
import '../transfer/transfer_page.dart';
import '../viewer/image_viewer_page.dart';
import '../viewer/media_player_page.dart';
import '../viewer/text_reader_page.dart';
import 'folder_picker_dialog.dart';

/// 上传时遇到同名文件的选择
enum _UploadChoice { overwrite, skip, cancelAll }

/// 目录排序依据
enum FileSortKey { name, time, size, type }

/// 上传进度状态
class _UploadState {
  const _UploadState({required this.label, required this.ratio});

  final String label;
  final double? ratio;
}

class BrowserPage extends ConsumerStatefulWidget {
  const BrowserPage({super.key, this.initialPath});

  /// 初始打开的目录；为空时从盘符列表开始
  final String? initialPath;

  @override
  ConsumerState<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends ConsumerState<BrowserPage> {
  /// 当前目录；null 表示根（盘符列表）
  String? _currentPath;

  /// 多选模式下选中的路径集合
  final Set<String> _selected = {};

  /// 排序方式、方向与视图模式
  FileSortKey _sortKey = FileSortKey.name;
  bool _sortAsc = true;
  bool _gridView = false;

  bool get _isRoot => _currentPath == null;
  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPath;
    if (initial != null) {
      _currentPath = initial.endsWith('/') ? initial : '$initial/';
      // 从搜索/收藏等入口进入时，也记入最近访问（等首帧后再写，避免构建期改状态）
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(recentsProvider.notifier).add(_currentPath!);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // 其他页面点"回到主页"时，重置回盘符列表
    ref.listen<int>(goHomeProvider, (previous, next) {
      if (!mounted) return;
      setState(() {
        _currentPath = null;
        _selected.clear();
      });
    });

    return PopScope(
      // 根目录且未多选时允许退出；多选状态先退出多选，否则返回上级
      canPop: _isRoot && !_selecting,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_selecting) {
          setState(() => _selected.clear());
        } else {
          _goUp();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _selecting
              ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: '退出多选',
                  onPressed: () => setState(() => _selected.clear()),
                )
              : (_isRoot ? null : BackButton(onPressed: _goUp)),
          title: Text(_selecting ? '已选 ${_selected.length} 项' : _title()),
          actions:
              _selecting ? _buildSelectionActions() : _buildNormalActions(),
        ),
        body: _isRoot ? _buildDrives() : _buildListing(_currentPath!),
      ),
    );
  }

  // ------------------------- 顶部操作 -------------------------

  /// 普通模式的操作按钮
  List<Widget> _buildNormalActions() {
    final tasks = ref.watch(transferCenterProvider);
    final running =
        tasks.where((task) => task.status == TransferStatus.running).length;

    return [
      if (!_isRoot)
        IconButton(
          tooltip: '回到主页',
          icon: const Icon(Icons.home_rounded),
          onPressed: _goHome,
        ),
      if (!_isRoot)
        IconButton(
          tooltip: '搜索',
          icon: const Icon(Icons.search_rounded),
          onPressed: _openSearch,
        ),
      if (!_isRoot)
        IconButton(
          tooltip: '上传文件',
          icon: const Icon(Icons.upload_file_rounded),
          onPressed: _pickAndUpload,
        ),
      IconButton(
        tooltip: '传输记录',
        onPressed: _openTransfers,
        icon: Badge(
          isLabelVisible: running > 0,
          label: Text('$running'),
          child: const Icon(Icons.swap_vert_rounded),
        ),
      ),
      PopupMenuButton<String>(
        onSelected: _onMenuSelected,
        itemBuilder: (context) => _buildMenuItems(),
      ),
    ];
  }

  /// 溢出菜单项
  List<PopupMenuEntry<String>> _buildMenuItems() {
    final path = _currentPath;
    final isFavorite =
        path != null && ref.read(favoritesProvider).contains(path);

    return [
      if (!_isRoot) ...[
        const PopupMenuItem(
          value: 'mkdir',
          child: Row(
            children: [
              Icon(Icons.create_new_folder_outlined),
              SizedBox(width: 8),
              Text('新建文件夹'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'sort',
          child: Row(
            children: [
              Icon(Icons.sort_rounded),
              SizedBox(width: 8),
              Text('排序方式'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'view',
          child: Row(
            children: [
              Icon(_gridView
                  ? Icons.view_list_rounded
                  : Icons.grid_view_rounded),
              const SizedBox(width: 8),
              Text(_gridView ? '切换为列表' : '切换为网格'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'fav',
          child: Row(
            children: [
              Icon(isFavorite
                  ? Icons.star_rounded
                  : Icons.star_border_rounded),
              const SizedBox(width: 8),
              Text(isFavorite ? '取消收藏' : '收藏此文件夹'),
            ],
          ),
        ),
      ],
      const PopupMenuItem(
        value: 'settings',
        child: Row(
          children: [
            Icon(Icons.settings_outlined),
            SizedBox(width: 8),
            Text('设置'),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'refresh',
        child: Row(
          children: [
            Icon(Icons.refresh_rounded),
            SizedBox(width: 8),
            Text('刷新'),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'logout',
        child: Row(
          children: [
            Icon(Icons.logout_rounded),
            SizedBox(width: 8),
            Text('断开连接'),
          ],
        ),
      ),
    ];
  }

  /// 处理溢出菜单点击
  void _onMenuSelected(String value) {
    switch (value) {
      case 'mkdir':
        _createFolder();
      case 'sort':
        _showSortSheet();
      case 'view':
        setState(() => _gridView = !_gridView);
      case 'fav':
        {
          final path = _currentPath;
          if (path != null) {
            ref.read(favoritesProvider.notifier).toggle(path);
          }
        }
      case 'settings':
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
        );
      case 'refresh':
        _refreshCurrent();
      case 'logout':
        ref.read(sessionProvider.notifier).logout();
    }
  }

  /// 打开搜索页
  void _openSearch() {
    final path = _currentPath;
    if (path == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SearchPage(rootPath: path)),
    );
  }

  /// 打开传输记录页
  void _openTransfers() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const TransferPage()),
    );
  }

  /// 排序方式底部弹窗
  Future<void> _showSortSheet() {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          void apply(VoidCallback change) {
            setState(change);
            setSheetState(() {});
          }

          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in <(String, FileSortKey)>[
                  ('按名称', FileSortKey.name),
                  ('按修改时间', FileSortKey.time),
                  ('按大小', FileSortKey.size),
                  ('按类型', FileSortKey.type),
                ])
                  ListTile(
                    title: Text(option.$1),
                    trailing: _sortKey == option.$2
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => apply(() => _sortKey = option.$2),
                  ),
                SwitchListTile(
                  title: const Text('升序排列'),
                  value: _sortAsc,
                  onChanged: (value) => apply(() => _sortAsc = value),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 多选模式的操作按钮
  List<Widget> _buildSelectionActions() {
    return [
      if (_selected.length == 1)
        IconButton(
          tooltip: '重命名',
          icon: const Icon(Icons.drive_file_rename_outline),
          onPressed: _renameSelected,
        ),
      IconButton(
        tooltip: '移动',
        icon: const Icon(Icons.drive_file_move_outline),
        onPressed: _moveSelected,
      ),
      IconButton(
        tooltip: '删除',
        icon: const Icon(Icons.delete_outline),
        onPressed: _deleteSelected,
      ),
      IconButton(
        tooltip: '全选',
        icon: const Icon(Icons.select_all_rounded),
        onPressed: _selectAll,
      ),
      IconButton(
        tooltip: '回到主页',
        icon: const Icon(Icons.home_rounded),
        onPressed: _goHome,
      ),
    ];
  }

  /// 回到主页（盘符列表）
  void _goHome() {
    setState(() {
      _currentPath = null;
      _selected.clear();
    });
  }

  // ------------------------- 导航与选择 -------------------------

  /// 标题：根目录显示"我的电脑"，否则显示当前文件夹名
  String _title() {
    final path = _currentPath;
    if (path == null) return '我的电脑';
    return pathName(path);
  }

  /// 进入子文件夹
  void _openFolder(String path) {
    final folder = path.endsWith('/') ? path : '$path/';
    setState(() {
      _currentPath = folder;
      _selected.clear();
    });
    // 记录最近访问（异步写入本地，不阻塞界面）
    ref.read(recentsProvider.notifier).add(folder);
  }

  /// 返回上一级目录；已在盘符根目录时回到盘符列表
  void _goUp() {
    final path = _currentPath;
    if (path == null) return;
    setState(() {
      final trimmed =
          path.endsWith('/') ? path.substring(0, path.length - 1) : path;
      final idx = trimmed.lastIndexOf('/');
      if (idx <= 1) {
        // 例如 "D:/Photos" → 上级是盘符根，直接回到盘符列表
        _currentPath = null;
      } else {
        _currentPath = '${trimmed.substring(0, idx)}/';
      }
      _selected.clear();
    });
  }

  /// 刷新当前层级的数据
  void _refreshCurrent() {
    final path = _currentPath;
    if (path == null) {
      ref.invalidate(drivesProvider);
    } else {
      ref.invalidate(listingProvider(path));
    }
  }

  /// 切换单项选中状态
  void _toggleSelected(String path) {
    setState(() {
      if (!_selected.remove(path)) {
        _selected.add(path);
      }
    });
  }

  /// 长按进入多选并选中该项
  void _enterSelection(String path) {
    setState(() => _selected.add(path));
  }

  /// 全选当前目录的项目
  void _selectAll() {
    final path = _currentPath;
    if (path == null) return;
    final listing = ref.read(listingProvider(path)).valueOrNull;
    if (listing == null) return;
    setState(() {
      _selected.addAll(listing.items.map((item) => item.path));
    });
  }

  // ------------------------- 文件操作 -------------------------

  /// 新建文件夹
  Future<void> _createFolder() async {
    final dir = _currentPath;
    if (dir == null) return;
    final name = await _promptText(title: '新建文件夹', hint: '文件夹名称');
    if (name == null || name.isEmpty) return;
    try {
      await ref.read(apiClientProvider).mkdir(dir, name);
      _refreshCurrent();
    } catch (e) {
      _showError(e);
    }
  }

  /// 重命名单个选中项
  Future<void> _renameSelected() async {
    if (_selected.length != 1) return;
    final path = _selected.first;
    final name = await _promptText(title: '重命名', initial: pathName(path));
    if (name == null || name.isEmpty) return;
    try {
      await ref.read(apiClientProvider).rename(path, name);
      if (!mounted) return;
      setState(() => _selected.clear());
      _refreshCurrent();
    } catch (e) {
      _showError(e);
    }
  }

  /// 移动选中项到指定文件夹
  Future<void> _moveSelected() async {
    final paths = _selected.toList();
    if (paths.isEmpty) return;
    final target = await showDialog<String>(
      context: context,
      builder: (_) =>
          FolderPickerDialog(title: '移动到', initialPath: _currentPath),
    );
    if (target == null || !mounted) return;
    try {
      final result =
          await ref.read(apiClientProvider).moveItems(paths, target);
      if (!mounted) return;
      setState(() => _selected.clear());
      _refreshCurrent();
      _showBatchResult('移动', result);
    } catch (e) {
      _showError(e);
    }
  }

  /// 删除选中项（服务端移入回收站）
  Future<void> _deleteSelected() async {
    final paths = _selected.toList();
    if (paths.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('移入回收站'),
        content: Text('确定把选中的 ${paths.length} 个项目移到回收站吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await ref.read(apiClientProvider).deleteItems(paths);
      if (!mounted) return;
      setState(() => _selected.clear());
      _refreshCurrent();
      _showBatchResult('删除', result);
    } catch (e) {
      _showError(e);
    }
  }

  /// 选择本地文件并上传到当前目录（支持多选、进度、重名处理）
  Future<void> _pickAndUpload() async {
    final dir = _currentPath;
    if (dir == null) return;

    List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles();
    } catch (e) {
      if (mounted) _showError(e);
      return;
    }
    if (!mounted || picked.isEmpty) return;
    final files = picked;

    final progress = ValueNotifier<_UploadState>(
      const _UploadState(label: '准备上传…', ratio: 0),
    );
    // 不可关闭的上传进度框
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('正在上传'),
          content: ValueListenableBuilder<_UploadState>(
            valueListenable: progress,
            builder: (context, state, child) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.label,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(value: state.ratio),
              ],
            ),
          ),
        ),
      ),
    );

    var uploaded = 0;
    var cancelled = false;
    // 先取出传输中心，避免页面销毁后无法再访问 ref
    final transfers = ref.read(transferCenterProvider.notifier);
    try {
      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        var overwrite = false;
        final taskId = transfers.start(
          name: file.name,
          kind: TransferKind.upload,
          note: '上传到 $dir',
        );

        while (true) {
          progress.value = _UploadState(
            label: '正在上传 ${i + 1}/${files.length}：${file.name}',
            ratio: 0,
          );
          try {
            await _uploadPickedFile(
              file,
              dir,
              overwrite: overwrite,
              onProgress: (sent, total) {
                final percent = total > 0 ? sent * 100 ~/ total : null;
                final ratio = total > 0 ? sent / total : null;
                progress.value = _UploadState(
                  label: '正在上传 ${i + 1}/${files.length}：${file.name}'
                      '${percent == null ? '' : '\n$percent%'}',
                  ratio: ratio,
                );
                transfers.updateProgress(taskId, ratio);
              },
            );
            uploaded++;
            transfers.complete(taskId);
            break;
          } on FileExistsException {
            final choice = await _askUploadConflict(file.name);
            if (choice == _UploadChoice.overwrite) {
              overwrite = true;
              continue;
            }
            if (choice == _UploadChoice.skip) {
              transfers.cancel(taskId, note: '已跳过同名文件');
              break;
            }
            transfers.cancel(taskId, note: '已取消剩余上传');
            cancelled = true;
            break;
          } catch (e) {
            transfers.fail(taskId, friendlyError(e));
            rethrow;
          }
        }
        if (cancelled) break;
      }
    } catch (e) {
      if (mounted) _showError(e);
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop(); // 关闭进度框
      }
      progress.dispose();
      if (uploaded > 0 && mounted) {
        _refreshCurrent();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已上传 $uploaded 个文件')),
        );
      }
    }
  }

  /// 上传单个已选文件（兼容 Android SAF 只提供流、不提供本地路径的情况）
  Future<void> _uploadPickedFile(
    PlatformFile file,
    String dir, {
    required bool overwrite,
    required void Function(int sent, int total) onProgress,
  }) async {
    final api = ref.read(apiClientProvider);

    final localPath = file.path;
    if (localPath != null) {
      return api.uploadFile(
        dir,
        fileName: file.name,
        localPath: localPath,
        overwrite: overwrite,
        onProgress: onProgress,
      );
    }

    final length = await file.length();
    if (length != null) {
      return api.uploadFile(
        dir,
        fileName: file.name,
        streamBuilder: file.readAsByteStream,
        streamLength: length,
        overwrite: overwrite,
        onProgress: onProgress,
      );
    }

    // 拿不到文件大小时退化为整文件读入内存再上传
    final bytes = await file.readAsBytes();
    return api.uploadFile(
      dir,
      fileName: file.name,
      bytes: bytes,
      overwrite: overwrite,
      onProgress: onProgress,
    );
  }

  /// 上传遇到同名文件时询问用户
  Future<_UploadChoice> _askUploadConflict(String name) async {
    if (!mounted) return _UploadChoice.cancelAll;
    final choice = await showDialog<_UploadChoice>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('文件已存在'),
        content: Text('目标文件夹中已有同名项目：\n$name'),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _UploadChoice.cancelAll),
            child: const Text('取消剩余上传'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, _UploadChoice.skip),
            child: const Text('跳过'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _UploadChoice.overwrite),
            child: const Text('覆盖'),
          ),
        ],
      ),
    );
    return choice ?? _UploadChoice.skip;
  }

  /// 通用文本输入对话框
  Future<String?> _promptText({
    required String title,
    String? initial,
    String hint = '',
  }) {
    final controller = TextEditingController(text: initial ?? '');
    final future = showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    return future.whenComplete(controller.dispose);
  }

  /// 展示批量操作结果
  void _showBatchResult(String action, BatchResult result) {
    if (!mounted) return;
    final text = result.failed.isEmpty
        ? '$action完成：${result.succeeded.length} 项'
        : '$action完成 ${result.succeeded.length} 项，失败 ${result.failed.length} 项'
            '（${result.failed.first.error}）';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // ------------------------- 列表视图 -------------------------

  /// 盘符列表视图
  Widget _buildDrives() {
    final asyncDrives = ref.watch(drivesProvider);
    final serverName = ref.watch(sessionProvider).serverName;
    final favorites = ref.watch(favoritesProvider);
    final recents = ref.watch(recentsProvider);
    final showRecents = ref.watch(showRecentsProvider);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(drivesProvider);
        try {
          await ref.read(drivesProvider.future);
        } catch (_) {
          // 刷新失败时由下方错误视图展示原因
        }
      },
      child: asyncDrives.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _buildError(error),
        data: (drives) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            if (serverName != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Text(
                  '已连接：$serverName',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            _buildLocalStorageCard(),
            if (drives.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('没有找到可用的磁盘')),
              ),
            ...drives.map(_buildDriveCard),
            if (favorites.isNotEmpty) ...[
              _buildSectionHeader('收藏'),
              ...favorites.map(
                (path) => _buildLocationTile(path, isFavorite: true),
              ),
            ],
            if (showRecents && recents.isNotEmpty) ...[
              _buildSectionHeader(
                '最近访问',
                action: TextButton(
                  onPressed: () =>
                      ref.read(recentsProvider.notifier).clear(),
                  child: const Text('清空'),
                ),
              ),
              ...recents.map(
                (path) => _buildLocationTile(path, isFavorite: false),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 首页入口：手机本机存储
  Widget _buildLocalStorageCard() {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Icon(
            Icons.smartphone_rounded,
            color: theme.colorScheme.onPrimaryContainer,
          ),
        ),
        title: const Text('本机存储'),
        subtitle: const Text('浏览手机文件，下载默认保存到 Download'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const LocalBrowserPage(),
          ),
        ),
      ),
    );
  }

  /// 首页分区标题（可带右侧操作按钮）
  Widget _buildSectionHeader(String title, {Widget? action}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          ?action,
        ],
      ),
    );
  }

  /// 收藏 / 最近访问的目录条目
  Widget _buildLocationTile(String path, {required bool isFavorite}) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(Icons.folder_rounded, color: Colors.amber.shade700),
      title: Text(
        pathName(path),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        path,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall,
      ),
      trailing: isFavorite
          ? IconButton(
              tooltip: '取消收藏',
              icon: const Icon(Icons.star_rounded, color: Colors.amber),
              onPressed: () =>
                  ref.read(favoritesProvider.notifier).toggle(path),
            )
          : const Icon(Icons.chevron_right_rounded),
      onTap: () => _openFolder(path),
    );
  }

  /// 单个磁盘卡片：显示容量与占用进度
  Widget _buildDriveCard(DriveInfo drive) {
    final theme = Theme.of(context);
    final used = (drive.total - drive.free).clamp(0, drive.total);
    final ratio = drive.total > 0 ? used / drive.total : 0.0;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        leading: Icon(
          Icons.storage_rounded,
          color: theme.colorScheme.primary,
          size: 32,
        ),
        title: Text(drive.name, style: theme.textTheme.titleMedium),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
            const SizedBox(height: 6),
            Text(
              '可用 ${formatBytes(drive.free)}，共 ${formatBytes(drive.total)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _openFolder(drive.path),
      ),
    );
  }

  /// 目录内容视图
  Widget _buildListing(String path) {
    final asyncListing = ref.watch(listingProvider(path));

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(listingProvider(path));
        try {
          await ref.read(listingProvider(path).future);
        } catch (_) {
          // 刷新失败时由下方错误视图展示原因
        }
      },
      child: asyncListing.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _buildError(error),
        data: (listing) {
          final items = _sortedItems(listing.items);
          if (items.isEmpty) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 140),
                Icon(
                  Icons.folder_open_rounded,
                  size: 56,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(height: 12),
                const Center(child: Text('这个文件夹是空的')),
              ],
            );
          }
          if (_gridView) {
            return GridView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.8,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) => _buildGridTile(items[index]),
            );
          }
          return ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: items.length,
            separatorBuilder: (_, _) =>
                const Divider(height: 1, indent: 72, endIndent: 16),
            itemBuilder: (context, index) => _buildFileTile(items[index]),
          );
        },
      ),
    );
  }

  /// 按当前排序规则排序（文件夹始终排在前面）
  List<FileEntry> _sortedItems(List<FileEntry> source) {
    final items = [...source];

    int compare(FileEntry a, FileEntry b) {
      switch (_sortKey) {
        case FileSortKey.name:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case FileSortKey.time:
          return a.mtime.compareTo(b.mtime);
        case FileSortKey.size:
          return a.size.compareTo(b.size);
        case FileSortKey.type:
          final byType = a.extension.compareTo(b.extension);
          return byType != 0
              ? byType
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    }

    items.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      final result = compare(a, b);
      return _sortAsc ? result : -result;
    });
    return items;
  }

  /// 网格视图中的单个条目：图片显示缩略图
  Widget _buildGridTile(FileEntry entry) {
    final theme = Theme.of(context);
    final selected = _selected.contains(entry.path);

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        if (_selecting) {
          _toggleSelected(entry.path);
        } else if (entry.isDir) {
          _openFolder(entry.path);
        } else {
          _openEntry(entry);
        }
      },
      onLongPress: () => _enterSelection(entry.path),
      child: Container(
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.12)
              : theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : Colors.transparent,
          ),
        ),
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(child: _buildGridPreview(entry, theme)),
                  if (_selecting)
                    Align(
                      alignment: Alignment.topRight,
                      child: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 20,
                        color: selected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outline,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              entry.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  /// 网格预览：图片用缩略图，其他用类型图标
  Widget _buildGridPreview(FileEntry entry, ThemeData theme) {
    if (!hasThumbnail(entry)) {
      return _buildGridIcon(entry, theme);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        ref.read(apiClientProvider).thumbUrl(entry.path, size: 320),
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return _buildGridIcon(entry, theme);
        },
        errorBuilder: (context, error, stackTrace) =>
            _buildGridIcon(entry, theme),
      ),
    );
  }

  Widget _buildGridIcon(FileEntry entry, ThemeData theme) {
    return Icon(
      fileIcon(entry),
      size: 44,
      color: entry.isDir
          ? Colors.amber.shade700
          : theme.colorScheme.onSurfaceVariant,
    );
  }

  /// 文件 / 文件夹条目
  Widget _buildFileTile(FileEntry entry) {
    final theme = Theme.of(context);
    final isDir = entry.isDir;
    final selected = _selected.contains(entry.path);

    return ListTile(
      selected: selected,
      selectedTileColor: theme.colorScheme.primary.withValues(alpha: 0.08),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: _buildFileLeading(entry),
      title: Text(
        entry.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyLarge,
      ),
      subtitle: Text(
        isDir
            ? '文件夹'
            : '${formatBytes(entry.size)} · ${formatMtime(entry.mtime)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall,
      ),
      trailing: _selecting
          ? Checkbox(
              value: selected,
              onChanged: (_) => _toggleSelected(entry.path),
            )
          : Icon(
              isDir ? Icons.chevron_right_rounded : Icons.download_rounded,
              color: theme.colorScheme.outline,
            ),
      onTap: () {
        if (_selecting) {
          _toggleSelected(entry.path);
        } else if (isDir) {
          _openFolder(entry.path);
        } else {
          _openEntry(entry);
        }
      },
      onLongPress: () => _enterSelection(entry.path),
    );
  }

  /// 文件前缀区域：图片优先显示缩略图，其他显示文件类型图标
  Widget _buildFileLeading(FileEntry entry) {
    if (!hasThumbnail(entry)) {
      return _buildIconBox(entry);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        ref.read(apiClientProvider).thumbUrl(entry.path, size: 96),
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        // 缩略图加载中或失败时回退到类型图标，避免布局跳动
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return _buildIconBox(entry);
        },
        errorBuilder: (context, error, stackTrace) => _buildIconBox(entry),
      ),
    );
  }

  /// 文件类型图标方块
  Widget _buildIconBox(FileEntry entry) {
    final theme = Theme.of(context);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: entry.isDir
            ? Colors.amber.withValues(alpha: 0.16)
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        fileIcon(entry),
        size: 24,
        color: entry.isDir
            ? Colors.amber.shade800
            : theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  /// 点击文件：图片进浏览页、文本进阅读器、音视频进播放页、其他走下载
  void _openEntry(FileEntry entry) {
    if (isImageFile(entry)) {
      _openImageViewer(entry);
      return;
    }
    if (isTextFile(entry)) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TextReaderPage(entry: entry),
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
          ),
        ),
      );
      return;
    }
    _download(entry);
  }

  /// 打开图片浏览页，可在当前目录所有图片之间左右滑动
  void _openImageViewer(FileEntry entry) {
    final path = _currentPath;
    var images = <FileEntry>[entry];
    if (path != null) {
      final listing = ref.read(listingProvider(path)).valueOrNull;
      final listed = listing?.items.where(isImageFile).toList();
      if (listed != null && listed.isNotEmpty) {
        images = listed;
      }
    }
    final index = images.indexWhere((item) => item.path == entry.path);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ImageViewerPage(
          images: images,
          initialIndex: index < 0 ? 0 : index,
        ),
      ),
    );
  }

  /// 请求出错时展示错误信息（登录过期时引导重新登录）
  Widget _buildError(Object error) {
    final theme = Theme.of(context);
    final expired = isAuthExpired(error);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded,
                size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: 16),
            Text(friendlyError(error), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (expired)
              FilledButton(
                onPressed: () => ref.read(sessionProvider.notifier).logout(),
                child: const Text('重新登录'),
              )
            else
              OutlinedButton(
                onPressed: _refreshCurrent,
                child: const Text('重试'),
              ),
          ],
        ),
      ),
    );
  }

  // ------------------------- 下载 -------------------------

  /// 下载文件：后台加入传输队列，自动保存到 Download，只给轻量提示
  Future<void> _download(FileEntry entry) async {
    // 先取出依赖，避免页面销毁后无法再访问 ref
    final api = ref.read(apiClientProvider);
    final transfers = ref.read(transferCenterProvider.notifier);
    final customDir = ref.read(downloadDirProvider);
    final tempDir = await getTemporaryDirectory();
    final tempPath = '${tempDir.path}/${entry.name}';

    final taskId = transfers.start(
      name: entry.name,
      kind: TransferKind.download,
      note: '来自 ${entry.path}',
    );

    // 入队提示：不阻塞界面，可继续浏览
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${entry.name} 已加入传输队列'),
            duration: const Duration(seconds: 2),
          ),
        );
    }

    try {
      // 清理可能残留的同名临时文件
      final tempFile = File(tempPath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      await api.downloadFile(
        entry.path,
        tempPath,
        onProgress: (received, total) {
          transfers.updateProgress(
            taskId,
            total > 0 ? received / total : null,
          );
        },
      );
    } catch (e) {
      transfers.fail(taskId, friendlyError(e));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${entry.name} 下载失败：${friendlyError(e)}'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      await _cleanupFile(tempPath);
      return;
    }

    // 下载完成后自动保存到手机 Download 目录
    try {
      final savedName = await LocalFileService.saveToDownloads(
        sourcePath: tempPath,
        fileName: entry.name,
        targetDir: customDir,
      );
      final dirPath = customDir ?? LocalFileService.downloadsPath;
      final localPath = '$dirPath/$savedName';
      transfers.complete(
        taskId,
        note: '已保存到 $dirPath/$savedName',
        localPath: localPath,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('${entry.name} 传输完成'),
              duration: const Duration(seconds: 3),
              action: SnackBarAction(
                label: '查看',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LocalBrowserPage(initialPath: dirPath),
                  ),
                ),
              ),
            ),
          );
      }
    } catch (e) {
      transfers.fail(taskId, '保存到 Download 失败');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${entry.name} 保存失败'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      await _cleanupFile(tempPath);
    }
  }

  /// 清理临时文件（失败可忽略）
  Future<void> _cleanupFile(String path) async {
    try {
      await File(path).delete();
    } catch (_) {
      // 文件不存在或被占用时无需处理
    }
  }

  /// 展示错误提示；登录过期时直接退出登录回到连接页
  void _showError(Object error) {
    if (!mounted) return;
    if (isAuthExpired(error)) {
      ref.read(sessionProvider.notifier).logout();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(friendlyError(error))),
    );
  }
}
