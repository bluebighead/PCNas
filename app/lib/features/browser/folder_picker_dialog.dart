// 文件夹选择对话框：移动文件时用来挑选目标文件夹。
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils.dart';

class FolderPickerDialog extends ConsumerStatefulWidget {
  const FolderPickerDialog({super.key, required this.title, this.initialPath});

  /// 对话框标题（如"移动到"）
  final String title;

  /// 初始浏览目录；null 表示从磁盘列表开始
  final String? initialPath;

  @override
  ConsumerState<FolderPickerDialog> createState() => _FolderPickerDialogState();
}

class _FolderPickerDialogState extends ConsumerState<FolderPickerDialog> {
  String? _path;

  @override
  void initState() {
    super.initState();
    _path = widget.initialPath;
  }

  /// 当前显示的名称：目录名或标题
  String _title() {
    final path = _path;
    if (path == null) return widget.title;
    final trimmed =
        path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    final idx = trimmed.lastIndexOf('/');
    return idx < 0 ? trimmed : trimmed.substring(idx + 1);
  }

  /// 返回上一级；盘符根再往上回到磁盘列表
  void _goUp() {
    final path = _path;
    if (path == null) return;
    final trimmed =
        path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    final idx = trimmed.lastIndexOf('/');
    setState(() => _path = idx <= 1 ? null : '${trimmed.substring(0, idx)}/');
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: math.min(440, size.width - 40),
        height: size.height * 0.68,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Row(
                children: [
                  if (_path != null)
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      tooltip: '上一级',
                      onPressed: _goUp,
                    )
                  else
                    const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title(),
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          _path ?? '请选择磁盘',
                          style: Theme.of(context).textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _path == null ? _buildDrives() : _buildFolders(_path!),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed:
                        _path == null ? null : () => Navigator.pop(context, _path),
                    child: const Text('选择此文件夹'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 磁盘列表
  Widget _buildDrives() {
    final asyncDrives = ref.watch(drivesProvider);
    return asyncDrives.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(friendlyError(error), textAlign: TextAlign.center),
        ),
      ),
      data: (drives) => ListView.builder(
        itemCount: drives.length,
        itemBuilder: (context, index) {
          final drive = drives[index];
          return ListTile(
            leading: const Icon(Icons.storage_rounded),
            title: Text(drive.name),
            subtitle: Text('可用 ${formatBytes(drive.free)}'),
            onTap: () => setState(() => _path = drive.path),
          );
        },
      ),
    );
  }

  /// 子文件夹列表（只显示文件夹）
  Widget _buildFolders(String path) {
    final asyncListing = ref.watch(listingProvider(path));
    return asyncListing.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(friendlyError(error), textAlign: TextAlign.center),
        ),
      ),
      data: (listing) {
        final folders = listing.items.where((item) => item.isDir).toList();
        if (folders.isEmpty) {
          return const Center(child: Text('这里没有子文件夹'));
        }
        return ListView.builder(
          itemCount: folders.length,
          itemBuilder: (context, index) {
            final folder = folders[index];
            return ListTile(
              leading: Icon(Icons.folder_rounded, color: Colors.amber.shade700),
              title:
                  Text(folder.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => setState(() => _path = '${folder.path}/'),
            );
          },
        );
      },
    );
  }
}
