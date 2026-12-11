// 传输记录页：展示本次运行期间的上传/下载任务与状态，已完成下载可直接打开。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/home_navigation.dart';
import '../../core/local_file_service.dart';
import '../../core/models.dart';
import '../../core/transfer_center.dart';
import '../../core/utils.dart';
import '../viewer/local_image_viewer_page.dart';
import '../viewer/media_player_page.dart';
import '../viewer/text_reader_page.dart';

class TransferPage extends ConsumerWidget {
  const TransferPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(transferCenterProvider);
    final theme = Theme.of(context);
    final hasFinished =
        tasks.any((task) => task.status != TransferStatus.running);

    return Scaffold(
      appBar: AppBar(
        title: const Text('传输记录'),
        actions: [
          IconButton(
            tooltip: '回到主页',
            icon: const Icon(Icons.home_rounded),
            onPressed: () => goHome(context),
          ),
          if (hasFinished)
            TextButton(
              onPressed: () =>
                  ref.read(transferCenterProvider.notifier).clearFinished(),
              child: const Text('清空已完成'),
            ),
        ],
      ),
      body: tasks.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.swap_vert_rounded,
                      size: 56, color: theme.colorScheme.outline),
                  const SizedBox(height: 12),
                  const Text('暂时没有传输任务'),
                ],
              ),
            )
          : ListView.separated(
              itemCount: tasks.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, indent: 72),
              itemBuilder: (context, index) =>
                  _buildTile(context, theme, tasks[index]),
            ),
    );
  }

  /// 已完成下载且保存到手机的文件可以打开
  bool _canOpen(TransferTask task) =>
      task.status == TransferStatus.success &&
      task.kind == TransferKind.download &&
      task.localPath != null;

  /// 按类型打开：文本/图片/音视频走内置预览，其他交给系统（APK 进安装器）
  Future<void> _openTask(BuildContext context, TransferTask task) async {
    final path = task.localPath;
    if (path == null) return;

    final entry = FileEntry(
      name: task.name,
      path: path,
      isDir: false,
      size: 0,
      mtime: 0,
    );

    if (isTextFile(entry)) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TextReaderPage(entry: entry, localFile: true),
        ),
      );
      return;
    }
    if (isImageFile(entry)) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              LocalImageViewerPage(images: [entry], initialIndex: 0),
        ),
      );
      return;
    }
    if (isVideoFile(entry) || isAudioFile(entry)) {
      await Navigator.of(context).push(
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

    // 其他类型（含 APK）交给系统处理
    try {
      await LocalFileService.openLocalFile(path);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开该文件，可能已被移动或删除')),
      );
    }
  }

  /// 单个传输任务条目
  Widget _buildTile(
    BuildContext context,
    ThemeData theme,
    TransferTask task,
  ) {
    final running = task.status == TransferStatus.running;

    return ListTile(
      leading: Icon(
        task.kind == TransferKind.upload
            ? Icons.upload_rounded
            : Icons.download_rounded,
        color: theme.colorScheme.primary,
      ),
      title: Text(task.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          if (running)
            LinearProgressIndicator(value: task.progress)
          else
            Text(
              _statusText(task.status),
              style: theme.textTheme.bodySmall?.copyWith(
                color: task.status == TransferStatus.failed
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (task.note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              task.note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
      trailing: running
          ? Text('${((task.progress ?? 0) * 100).round()}%')
          : _canOpen(task)
              ? IconButton(
                  tooltip: '打开文件',
                  icon: const Icon(Icons.open_in_new_rounded),
                  color: theme.colorScheme.primary,
                  onPressed: () => _openTask(context, task),
                )
              : Icon(
                  switch (task.status) {
                    TransferStatus.success => Icons.check_circle_rounded,
                    TransferStatus.failed => Icons.error_rounded,
                    TransferStatus.cancelled => Icons.remove_circle_outline,
                    TransferStatus.running => Icons.hourglass_top_rounded,
                  },
                  color: task.status == TransferStatus.success
                      ? theme.colorScheme.primary
                      : task.status == TransferStatus.failed
                          ? theme.colorScheme.error
                          : theme.colorScheme.outline,
                ),
      onTap: _canOpen(task) ? () => _openTask(context, task) : null,
    );
  }

  String _statusText(TransferStatus status) {
    return switch (status) {
      TransferStatus.running => '进行中',
      TransferStatus.success => '已完成',
      TransferStatus.failed => '失败',
      TransferStatus.cancelled => '已取消',
    };
  }
}
