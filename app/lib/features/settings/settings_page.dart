// 设置页：自定义下载保存目录、是否展示最近访问。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/home_navigation.dart';
import '../../core/local_file_service.dart';
import '../../core/providers.dart';
import '../local/local_browser_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  /// 打开手机文件夹选择器，选中后保存为下载目录
  Future<void> _pickFolder(BuildContext context, WidgetRef ref) async {
    final current = ref.read(downloadDirProvider);
    final picked = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => LocalBrowserPage(
          initialPath: current ?? LocalFileService.storageRoot,
          folderPickMode: true,
        ),
      ),
    );
    if (picked == null) return;

    await ref.read(downloadDirProvider.notifier).setPath(picked);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('下载目录已设置为 $picked')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customDir = ref.watch(downloadDirProvider);
    final showRecents = ref.watch(showRecentsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
        actions: [
          IconButton(
            tooltip: '回到主页',
            icon: const Icon(Icons.home_rounded),
            onPressed: () => goHome(context),
          ),
        ],
      ),
      body: ListView(
        children: [
          _sectionHeader(context, '下载'),
          ListTile(
            leading: const Icon(Icons.folder_rounded),
            title: const Text('下载保存位置'),
            subtitle: Text(
              customDir ?? '系统默认（Download）',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _pickFolder(context, ref),
          ),
          if (customDir != null)
            Padding(
              padding: const EdgeInsets.only(left: 56, right: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      ref.read(downloadDirProvider.notifier).setPath(null),
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('恢复默认 Download'),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              '提示：自定义目录需要授予"所有文件访问"权限，否则保存会失败',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          const Divider(),
          _sectionHeader(context, '显示'),
          SwitchListTile(
            secondary: const Icon(Icons.history_rounded),
            title: const Text('主页显示"最近访问"'),
            value: showRecents,
            onChanged: (value) =>
                ref.read(showRecentsProvider.notifier).setValue(value),
          ),
          const Divider(),
          _sectionHeader(context, '关于'),
          const ListTile(
            leading: Icon(Icons.info_outline_rounded),
            title: Text('PC-NAS'),
            subtitle: Text('把电脑变成局域网 NAS'),
          ),
        ],
      ),
    );
  }

  /// 分区标题
  Widget _sectionHeader(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.titleSmall
            ?.copyWith(color: theme.colorScheme.primary),
      ),
    );
  }
}
