// 本地图片查看器：左右滑动切换、双指缩放（供本机浏览和传输记录复用）。
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/home_navigation.dart';
import '../../core/models.dart';

class LocalImageViewerPage extends StatefulWidget {
  const LocalImageViewerPage({
    super.key,
    required this.images,
    required this.initialIndex,
  });

  final List<FileEntry> images;
  final int initialIndex;

  @override
  State<LocalImageViewerPage> createState() => _LocalImageViewerPageState();
}

class _LocalImageViewerPageState extends State<LocalImageViewerPage> {
  late final PageController _pageController;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          '${_index + 1} / ${widget.images.length}  ${widget.images[_index].name}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15),
        ),
        actions: [
          IconButton(
            tooltip: '回到主页',
            icon: const Icon(Icons.home_rounded),
            onPressed: () => goHome(context),
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.images.length,
        onPageChanged: (index) => setState(() => _index = index),
        itemBuilder: (context, index) {
          final file = File(widget.images[index].path);
          return InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: Image.file(
                file,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => const Icon(
                  Icons.broken_image_rounded,
                  color: Colors.white54,
                  size: 56,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
