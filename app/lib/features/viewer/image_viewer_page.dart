// 图片全屏浏览页：左右滑动切换，双指缩放。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

import '../../core/home_navigation.dart';
import '../../core/models.dart';
import '../../core/providers.dart';

class ImageViewerPage extends ConsumerStatefulWidget {
  const ImageViewerPage({
    super.key,
    required this.images,
    this.initialIndex = 0,
  });

  /// 当前目录下的图片列表
  final List<FileEntry> images;

  /// 初始显示的序号
  final int initialIndex;

  @override
  ConsumerState<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends ConsumerState<ImageViewerPage> {
  late final PageController _pageController;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.images.length - 1);
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 带令牌的原图地址
    final api = ref.watch(apiClientProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.images.length}'),
        actions: [
          IconButton(
            tooltip: '回到主页',
            icon: const Icon(Icons.home_rounded),
            onPressed: () => goHome(context),
          ),
        ],
      ),
      body: PhotoViewGallery.builder(
        pageController: _pageController,
        itemCount: widget.images.length,
        onPageChanged: (index) => setState(() => _index = index),
        backgroundDecoration: const BoxDecoration(color: Colors.black),
        loadingBuilder: (context, event) {
          final total = event?.expectedTotalBytes;
          final loaded = event?.cumulativeBytesLoaded ?? 0;
          return Center(
            child: CircularProgressIndicator(
              value: total == null || total == 0 ? null : loaded / total,
              color: Colors.white,
            ),
          );
        },
        builder: (context, index) {
          final entry = widget.images[index];
          return PhotoViewGalleryPageOptions(
            imageProvider: NetworkImage(api.streamUrl(entry.path)),
            minScale: PhotoViewComputedScale.contained,
            maxScale: PhotoViewComputedScale.covered * 3,
            errorBuilder: (context, error, stackTrace) => const Center(
              child: Icon(
                Icons.broken_image_rounded,
                color: Colors.white54,
                size: 56,
              ),
            ),
          );
        },
      ),
    );
  }
}
