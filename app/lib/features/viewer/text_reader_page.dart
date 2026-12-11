// 文本阅读器：TXT/Markdown 纯文本阅读，支持字号/行距、夜间模式、查找和阅读位置记忆。
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/home_navigation.dart';
import '../../core/models.dart';
import '../../core/position_store.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';

class TextReaderPage extends ConsumerStatefulWidget {
  const TextReaderPage({super.key, required this.entry, this.localFile = false});

  final FileEntry entry;

  /// true 表示读取手机本地文件，false 表示从服务端读取
  final bool localFile;

  @override
  ConsumerState<TextReaderPage> createState() => _TextReaderPageState();
}

class _TextReaderPageState extends ConsumerState<TextReaderPage> {
  /// 每个懒加载块包含的行数，避免超大文本一次性排版导致卡顿
  static const _blockLines = 80;

  late final ScrollController _scroll;
  late final PositionStore _positions;
  late final SharedPreferences _prefs;

  TextFile? _file;
  String? _error;
  bool _loading = true;
  List<String> _blocks = const [];

  // 阅读设置（本地持久化）
  bool _dark = false;
  double _fontSize = 16;
  double _lineHeight = 1.6;

  // 查找状态
  bool _searching = false;
  final _searchController = TextEditingController();
  String _query = '';
  int _matchCount = 0;

  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    _prefs = ref.read(sharedPrefsProvider);
    _positions = PositionStore(_prefs, 'reader_positions');
    _scroll = ScrollController()..addListener(_onScroll);
    _dark = _prefs.getBool('reader_dark') ?? false;
    _fontSize = _prefs.getDouble('reader_font_size') ?? 16;
    _lineHeight = _prefs.getDouble('reader_line_height') ?? 1.6;
    _load();
  }

  /// 拉取文本并按行分块
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final file = widget.localFile
          ? await _readLocal(widget.entry)
          : await ref.read(apiClientProvider).fetchText(widget.entry.path);
      if (!mounted) return;

      final lines = file.content.split('\n');
      final blocks = <String>[];
      for (var i = 0; i < lines.length; i += _blockLines) {
        blocks.add(
          lines.sublist(i, math.min(i + _blockLines, lines.length)).join('\n'),
        );
      }

      setState(() {
        _file = file;
        _blocks = blocks;
        _loading = false;
      });
      _restorePosition();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e);
        _loading = false;
      });
    }
  }

  /// 读取手机本地文本：最多 2MB，UTF-8 失败时按 GBK 解码
  Future<TextFile> _readLocal(FileEntry entry) async {
    const limit = 2 * 1024 * 1024;
    final file = File(entry.path);
    final size = await file.length();
    final truncated = size > limit;

    final raf = await file.open();
    final bytes = await raf.read(truncated ? limit : size);
    await raf.close();

    // 截断可能切在多字节字符中间：先用前 64KB 判断是否为 UTF-8
    final sample = bytes.length > 65536 ? bytes.sublist(0, 65536) : bytes;
    var utf8Valid = true;
    try {
      utf8.decode(sample);
    } on FormatException {
      utf8Valid = false;
    }

    String content;
    String encoding;
    if (utf8Valid) {
      content = utf8.decode(bytes, allowMalformed: true);
      encoding = 'UTF-8';
    } else {
      try {
        content = gbk.decode(bytes);
        encoding = 'GBK';
      } catch (_) {
        content = utf8.decode(bytes, allowMalformed: true);
        encoding = 'UTF-8';
      }
    }

    return TextFile(
      name: entry.name,
      content: content,
      encoding: encoding,
      truncated: truncated,
      size: size,
    );
  }

  /// 恢复上次阅读位置（等列表完成首轮布局后再跳转）
  void _restorePosition() {
    final saved = _positions.get(widget.entry.path) ?? 0;
    if (saved <= 0) return;
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(
        saved.clamp(0.0, _scroll.position.maxScrollExtent).toDouble(),
      );
    });
  }

  /// 滚动时防抖保存位置
  void _onScroll() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted || !_scroll.hasClients) return;
      _positions.save(widget.entry.path, _scroll.offset);
    });
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (_scroll.hasClients) {
      _positions.save(widget.entry.path, _scroll.offset);
    }
    _scroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // ------------------------- 主题颜色 -------------------------

  /// 日间用米色纸张底色，夜间用深灰
  Color get _background =>
      _dark ? const Color(0xFF121212) : const Color(0xFFFDF9F3);
  Color get _foreground =>
      _dark ? const Color(0xFFE6E1DA) : const Color(0xFF2B2620);
  Color get _highlightColor =>
      _dark ? const Color(0xFF8A6D00) : const Color(0xFFFFE082);

  // ------------------------- 查找 -------------------------

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _query = '';
        _matchCount = 0;
        _searchController.clear();
      }
    });
  }

  void _onQueryChanged(String value) {
    final query = value.trim();
    final file = _file;
    setState(() {
      _query = query;
      _matchCount = (query.isEmpty || file == null)
          ? 0
          : RegExp(RegExp.escape(query), caseSensitive: false)
              .allMatches(file.content)
              .length;
    });
  }

  /// 把一段文本按关键字切成高亮片段
  TextSpan _buildSpan(String text) {
    if (_query.isEmpty) return TextSpan(text: text);

    final lowerText = text.toLowerCase();
    final lowerQuery = _query.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (start < text.length) {
      final index = lowerText.indexOf(lowerQuery, start);
      if (index < 0) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index)));
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + lowerQuery.length),
          style: TextStyle(
            backgroundColor: _highlightColor,
            color: Colors.black87,
          ),
        ),
      );
      start = index + lowerQuery.length;
    }
    return TextSpan(children: spans);
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: TextField(
        controller: _searchController,
        autofocus: true,
        style: TextStyle(color: _foreground),
        decoration: InputDecoration(
          hintText: '在文中查找…',
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_query.isNotEmpty)
                Text(
                  '$_matchCount 处',
                  style: TextStyle(fontSize: 12, color: _foreground.withValues(alpha: 0.6)),
                ),
              IconButton(
                tooltip: '关闭查找',
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: _toggleSearch,
              ),
            ],
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onChanged: _onQueryChanged,
      ),
    );
  }

  // ------------------------- 阅读设置 -------------------------

  void _toggleDark() {
    setState(() => _dark = !_dark);
    _prefs.setBool('reader_dark', _dark);
  }

  Future<void> _showSettings() {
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
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '阅读设置',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Text('字号'),
                      Expanded(
                        child: Slider(
                          value: _fontSize,
                          min: 12,
                          max: 28,
                          divisions: 16,
                          label: '${_fontSize.round()}',
                          onChanged: (value) => apply(() {
                            _fontSize = value;
                            _prefs.setDouble('reader_font_size', value);
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 28,
                        child: Text('${_fontSize.round()}',
                            textAlign: TextAlign.end),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Text('行距'),
                      Expanded(
                        child: Slider(
                          value: _lineHeight,
                          min: 1.2,
                          max: 2.4,
                          divisions: 12,
                          label: _lineHeight.toStringAsFixed(1),
                          onChanged: (value) => apply(() {
                            _lineHeight = value;
                            _prefs.setDouble('reader_line_height', value);
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 28,
                        child: Text(_lineHeight.toStringAsFixed(1),
                            textAlign: TextAlign.end),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('夜间模式'),
                    value: _dark,
                    onChanged: (value) => apply(() {
                      _dark = value;
                      _prefs.setBool('reader_dark', value);
                    }),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ------------------------- 界面 -------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        foregroundColor: _foreground,
        elevation: 0,
        title: Text(
          widget.entry.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: '回到主页',
            icon: const Icon(Icons.home_rounded),
            onPressed: () => goHome(context),
          ),
          IconButton(
            tooltip: '查找',
            icon: const Icon(Icons.search_rounded),
            onPressed: _toggleSearch,
          ),
          IconButton(
            tooltip: _dark ? '切换为日间' : '切换为夜间',
            icon: Icon(_dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
            onPressed: _toggleDark,
          ),
          IconButton(
            tooltip: '阅读设置',
            icon: const Icon(Icons.text_fields_rounded),
            onPressed: _showSettings,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_searching) _buildSearchBar(),
          Expanded(child: _buildContent()),
          SafeArea(top: false, child: _buildFooter()),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(color: _foreground.withValues(alpha: 0.6)),
      );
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

    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      itemCount: _blocks.length,
      itemBuilder: (context, index) => SelectableText.rich(
        _buildSpan(_blocks[index]),
        style: TextStyle(
          fontSize: _fontSize,
          height: _lineHeight,
          color: _foreground,
        ),
      ),
    );
  }

  /// 底部状态：编码与文件大小
  Widget _buildFooter() {
    final file = _file;
    if (file == null) return const SizedBox.shrink();
    final parts = [
      file.encoding,
      _formatSize(file.size),
      if (file.truncated) '仅显示前 2MB',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
      child: Text(
        parts.join(' · '),
        style: TextStyle(
          fontSize: 12,
          color: _foreground.withValues(alpha: 0.55),
        ),
      ),
    );
  }

  /// 字节数转可读大小
  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
