// 文件名搜索页：在当前目录下递归搜索，点击结果跳转到对应目录。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/home_navigation.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';
import '../browser/browser_page.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, required this.rootPath});

  /// 搜索起始目录
  final String rootPath;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  bool _loading = false;
  String? _error;
  List<FileEntry> _results = const [];
  bool _truncated = false;
  String _lastQuery = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 执行搜索
  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _lastQuery = query;
    });
    try {
      final result =
          await ref.read(apiClientProvider).searchFiles(widget.rootPath, query);
      if (!mounted) return;
      setState(() {
        _results = result.items;
        _truncated = result.truncated;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 打开结果：文件夹直达，文件跳到所在目录
  void _openResult(FileEntry entry) {
    final target = entry.isDir ? entry.path : (entry.parent ?? widget.rootPath);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BrowserPage(initialPath: target),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: const InputDecoration(
            hintText: '搜索当前目录下的文件',
            border: InputBorder.none,
          ),
        ),
        actions: [
          IconButton(
            tooltip: '回到主页',
            icon: const Icon(Icons.home_rounded),
            onPressed: () => goHome(context),
          ),
          IconButton(
            tooltip: '搜索',
            onPressed: _search,
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    final theme = Theme.of(context);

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
              OutlinedButton(onPressed: _search, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (_lastQuery.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_rounded,
                size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            const Text('输入文件名关键字后开始搜索'),
            const SizedBox(height: 4),
            Text(
              widget.rootPath,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    if (_results.isEmpty) {
      return const Center(child: Text('没有找到匹配的文件'));
    }

    return ListView.separated(
      itemCount: _results.length + 1,
      separatorBuilder: (_, index) => index == 0
          ? const SizedBox.shrink()
          : const Divider(height: 1, indent: 72, endIndent: 16),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '找到 ${_results.length} 个结果'
              '${_truncated ? '（结果过多，已截断）' : ''}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          );
        }
        final entry = _results[index - 1];
        return ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          leading: _buildLeading(entry),
          title: Text(
            entry.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            entry.parent ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
          trailing: Icon(
            entry.isDir ? Icons.chevron_right_rounded : Icons.open_in_new_rounded,
            color: theme.colorScheme.outline,
          ),
          onTap: () => _openResult(entry),
        );
      },
    );
  }

  /// 结果前缀：图片显示缩略图，其他显示类型图标
  Widget _buildLeading(FileEntry entry) {
    final theme = Theme.of(context);
    if (hasThumbnail(entry)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(
          ref.read(apiClientProvider).thumbUrl(entry.path, size: 96),
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _buildIcon(entry, theme),
        ),
      );
    }
    return _buildIcon(entry, theme);
  }

  Widget _buildIcon(FileEntry entry, ThemeData theme) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: entry.isDir
            ? Colors.amber.withValues(alpha: 0.16)
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        fileIcon(entry),
        size: 22,
        color: entry.isDir
            ? Colors.amber.shade800
            : theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
