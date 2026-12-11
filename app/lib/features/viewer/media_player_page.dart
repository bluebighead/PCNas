// 媒体播放页：视频使用自定义播放器（手势控制 + 进度记忆），音频使用简洁播放界面。
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/home_navigation.dart';
import '../../core/models.dart';
import '../../core/position_store.dart';
import '../../core/providers.dart';

class MediaPlayerPage extends ConsumerStatefulWidget {
  const MediaPlayerPage({
    super.key,
    required this.entry,
    required this.isVideo,
    this.localFile = false,
  });

  final FileEntry entry;

  /// true 播放视频，false 播放音频
  final bool isVideo;

  /// true 表示 entry.path 是手机本地路径，false 表示远程服务器路径
  final bool localFile;

  @override
  ConsumerState<MediaPlayerPage> createState() => _MediaPlayerPageState();
}

class _MediaPlayerPageState extends ConsumerState<MediaPlayerPage> {
  VideoPlayerController? _controller;
  String? _error;
  bool _loading = true;

  // ---------- 视频手势 / 控件状态 ----------
  late final PositionStore _positions;
  bool _controlsVisible = true;
  Timer? _hideTimer;
  Timer? _toastTimer;
  IconData? _toastIcon;
  String _toastText = '';

  Duration? _seekPreview;
  double _dragDx = 0;
  Duration _dragStartPosition = Duration.zero;

  bool _brightnessGesture = false;
  double _verticalStartValue = 0;
  double _verticalAccumulator = 0;
  double _dimLevel = 0;
  double _volume = 1;

  double _speed = 1;
  bool _longPressFast = false;
  bool _completedHandled = false;

  Offset? _doubleTapPosition;
  bool _fullscreen = false;
  double _lastSavedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _positions = PositionStore(ref.read(sharedPrefsProvider), 'video_positions');
    _initialize();
  }

  /// 初始化播放器（失败后点击重试会再次调用）
  Future<void> _initialize() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    // 本地文件直接读取，远程走带令牌的流地址
    final VideoPlayerController controller;
    if (widget.localFile) {
      controller = VideoPlayerController.file(File(widget.entry.path));
    } else {
      final url = ref.read(apiClientProvider).streamUrl(widget.entry.path);
      controller = VideoPlayerController.networkUrl(Uri.parse(url));
    }
    try {
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      // 恢复上次播放进度（太靠前或太靠后则不恢复）
      final saved = _positions.get(widget.entry.path) ?? 0;
      final durationSeconds = controller.value.duration.inSeconds;
      if (saved > 3 && saved < durationSeconds - 5) {
        await controller.seekTo(Duration(milliseconds: (saved * 1000).round()));
        _lastSavedSeconds = saved;
      }
      await controller.setVolume(_volume);
      await controller.play();
      controller.addListener(_onControllerTick);

      setState(() {
        _controller = controller;
        _loading = false;
      });
      _scheduleHideControls();
    } catch (e) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _error = '无法播放该文件，可能格式不支持或登录已过期';
        _loading = false;
      });
    }
  }

  /// 播放中每 5 秒记录一次进度，避免频繁写本地
  void _onControllerTick() {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    if (!value.isInitialized) return;

    final seconds = value.position.inMilliseconds / 1000;
    if ((seconds - _lastSavedSeconds).abs() >= 5) {
      _lastSavedSeconds = seconds;
      _positions.save(widget.entry.path, seconds);
    }

    // 播完清除进度并显示重播按钮
    if (value.isCompleted && !_completedHandled) {
      _completedHandled = true;
      _positions.save(widget.entry.path, 0);
      if (mounted) {
        setState(() => _controlsVisible = true);
      }
    }
  }

  /// 退出前保存最终进度
  Future<void> _saveProgress({bool finished = false}) async {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    final seconds = value.position.inMilliseconds / 1000;
    final remaining = value.duration.inMilliseconds / 1000 - seconds;
    if (finished || remaining < 5) {
      await _positions.save(widget.entry.path, 0);
    } else if (seconds > 3) {
      await _positions.save(widget.entry.path, seconds);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    final controller = _controller;
    if (controller != null) {
      controller.removeListener(_onControllerTick);
      _saveProgress(finished: controller.value.isCompleted);
      controller.dispose();
    }
    if (_fullscreen) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: _fullscreen
          ? null
          : AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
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
              ],
            ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded,
                  color: Colors.white54, size: 48),
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: Colors.white70),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white38),
                ),
                onPressed: _initialize,
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller!;
    if (widget.isVideo) {
      return _buildVideo(controller);
    }
    return _buildAudioPlayer(controller);
  }

  // ------------------------- 视频播放器 -------------------------

  Widget _buildVideo(VideoPlayerController controller) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, child) {
        final preview = _seekPreview;
        final shownPosition = preview ?? value.position;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
          onDoubleTap: _handleDoubleTap,
          onHorizontalDragStart: (_) => _startSeek(controller),
          onHorizontalDragUpdate: (details) => _updateSeek(controller, details),
          onHorizontalDragEnd: (_) => _endSeek(controller),
          onVerticalDragStart: _startVertical,
          onVerticalDragUpdate: (details) => _updateVertical(controller, details),
          onVerticalDragEnd: (_) => _scheduleHideControls(),
          onLongPressStart: (_) => _startFastForward(controller),
          onLongPressEnd: (_) => _endFastForward(controller),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: value.isInitialized
                    ? AspectRatio(
                        aspectRatio: value.aspectRatio,
                        child: VideoPlayer(controller),
                      )
                    : const SizedBox.shrink(),
              ),
              // 左侧上下滑用黑色遮罩模拟调暗
              IgnorePointer(
                child: Container(
                  color: Colors.black.withValues(
                    alpha: _dimLevel.clamp(0.0, 0.8).toDouble(),
                  ),
                ),
              ),
              if (_toastIcon != null) _buildToast(),
              if (preview != null) _buildSeekPreview(preview, value.duration),
              _buildControls(controller, value, shownPosition),
            ],
          ),
        );
      },
    );
  }

  /// 调亮度/音量/倍速时的中央提示
  Widget _buildToast() {
    return IgnorePointer(
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_toastIcon, color: Colors.white, size: 30),
              const SizedBox(height: 6),
              Text(
                _toastText,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 左右拖动时的进度预览
  Widget _buildSeekPreview(Duration position, Duration duration) {
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.only(top: 80),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '${_formatDuration(position)} / ${_formatDuration(duration)}',
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
        ),
      ),
    );
  }

  /// 视频控件层（顶部标题、中央播放键、底部进度与按钮）
  Widget _buildControls(
    VideoPlayerController controller,
    VideoPlayerValue value,
    Duration shownPosition,
  ) {
    final duration = value.duration;
    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    final posMs =
        shownPosition.inMilliseconds.toDouble().clamp(0.0, maxMs).toDouble();

    return IgnorePointer(
      ignoring: !_controlsVisible,
      child: AnimatedOpacity(
        opacity: _controlsVisible ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black54,
                Colors.transparent,
                Colors.transparent,
                Colors.black87,
              ],
              stops: const [0, 0.25, 0.6, 1],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    if (_fullscreen)
                      IconButton(
                        tooltip: '退出全屏',
                        icon: const Icon(Icons.arrow_back_rounded,
                            color: Colors.white),
                        onPressed: _exitFullscreen,
                      )
                    else
                      const SizedBox(width: 8),
                    IconButton(
                      tooltip: '回到主页',
                      icon: const Icon(Icons.home_rounded, color: Colors.white),
                      onPressed: () => goHome(context),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          widget.entry.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 15),
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (value.isCompleted)
                  IconButton(
                    iconSize: 64,
                    tooltip: '重播',
                    icon: const Icon(Icons.replay_rounded, color: Colors.white),
                    onPressed: () {
                      _completedHandled = false;
                      controller.seekTo(Duration.zero);
                      controller.play();
                      _scheduleHideControls();
                    },
                  )
                else
                  IconButton(
                    iconSize: 64,
                    tooltip: value.isPlaying ? '暂停' : '播放',
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_circle_filled_rounded
                          : Icons.play_circle_fill_rounded,
                      color: Colors.white,
                    ),
                    onPressed: () {
                      if (value.isPlaying) {
                        controller.pause();
                      } else {
                        controller.play();
                      }
                      _scheduleHideControls();
                    },
                  ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  child: Row(
                    children: [
                      Text(
                        _formatDuration(shownPosition),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12),
                      ),
                      Expanded(
                        child: Slider(
                          value: posMs,
                          max: maxMs,
                          onChanged: (v) {
                            _cancelHideTimer();
                            setState(() {
                              _seekPreview =
                                  Duration(milliseconds: v.round());
                            });
                          },
                          onChangeEnd: (v) {
                            controller.seekTo(Duration(milliseconds: v.round()));
                            setState(() {
                              _seekPreview = null;
                              _completedHandled = false;
                            });
                            _scheduleHideControls();
                          },
                        ),
                      ),
                      Text(
                        _formatDuration(duration),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: _volume == 0 ? '取消静音' : '静音',
                        icon: Icon(
                          _volume == 0
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          color: Colors.white70,
                        ),
                        onPressed: () {
                          setState(() => _volume = _volume == 0 ? 1 : 0);
                          controller.setVolume(_volume);
                          _scheduleHideControls();
                        },
                      ),
                      PopupMenuButton<double>(
                        initialValue: _speed,
                        tooltip: '倍速',
                        onSelected: (value) {
                          _speed = value;
                          controller.setPlaybackSpeed(value);
                          _scheduleHideControls();
                        },
                        itemBuilder: (context) => [
                          for (final s in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                            PopupMenuItem(value: s, child: Text('${s}x')),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 12),
                          child: Text(
                            '${_speed}x',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 13),
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: _fullscreen ? '退出全屏' : '全屏',
                        icon: Icon(
                          _fullscreen
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                          color: Colors.white70,
                        ),
                        onPressed: _fullscreen ? _exitFullscreen : _enterFullscreen,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------- 手势处理 -------------------------

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHideControls();
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    if (!(_controller?.value.isPlaying ?? false)) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  void _cancelHideTimer() => _hideTimer?.cancel();

  void _startSeek(VideoPlayerController controller) {
    _dragDx = 0;
    _dragStartPosition = controller.value.position;
    _cancelHideTimer();
  }

  /// 左右拖动：每像素约 0.35 秒
  void _updateSeek(
    VideoPlayerController controller,
    DragUpdateDetails details,
  ) {
    _dragDx += details.delta.dx;
    final offset = Duration(milliseconds: (_dragDx * 350).round());
    final target = _dragStartPosition + offset;
    final duration = controller.value.duration;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > duration ? duration : target);
    setState(() => _seekPreview = clamped);
  }

  void _endSeek(VideoPlayerController controller) {
    final preview = _seekPreview;
    if (preview != null) {
      controller.seekTo(preview);
      setState(() {
        _seekPreview = null;
        _completedHandled = false;
      });
    }
    _scheduleHideControls();
  }

  void _startVertical(DragStartDetails details) {
    _brightnessGesture =
        details.localPosition.dx < MediaQuery.of(context).size.width / 2;
    _verticalStartValue = _brightnessGesture ? _dimLevel / 0.75 : _volume;
    _verticalAccumulator = 0;
    _cancelHideTimer();
  }

  /// 上下拖动：左半屏调暗（模拟亮度），右半屏调音量
  void _updateVertical(
    VideoPlayerController controller,
    DragUpdateDetails details,
  ) {
    final span = MediaQuery.of(context).size.height * 0.6;
    _verticalAccumulator -= details.delta.dy;
    final value = (_verticalStartValue + _verticalAccumulator / span)
        .clamp(0.0, 1.0)
        .toDouble();

    if (_brightnessGesture) {
      setState(() => _dimLevel = value * 0.75);
      _showToast(Icons.brightness_6_rounded, '亮度 ${(value * 100).round()}%');
    } else {
      setState(() => _volume = value);
      controller.setVolume(value);
      _showToast(
        value == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
        '音量 ${(value * 100).round()}%',
      );
    }
  }

  void _handleDoubleTap() {
    final controller = _controller;
    if (controller == null) return;
    final width = MediaQuery.of(context).size.width;
    final x = _doubleTapPosition?.dx ?? width / 2;
    final forward = x >= width / 2;

    final duration = controller.value.duration;
    var target =
        controller.value.position + Duration(seconds: forward ? 10 : -10);
    if (target < Duration.zero) target = Duration.zero;
    if (target > duration) target = duration;

    controller.seekTo(target);
    _completedHandled = false;
    _showToast(
      forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
      forward ? '快进 10 秒' : '快退 10 秒',
    );
    _scheduleHideControls();
  }

  /// 长按临时 2 倍速
  void _startFastForward(VideoPlayerController controller) {
    if (_longPressFast) return;
    _longPressFast = true;
    controller.setPlaybackSpeed(2.0);
    _showToast(Icons.fast_forward_rounded, '2x 倍速播放中');
  }

  void _endFastForward(VideoPlayerController controller) {
    if (!_longPressFast) return;
    _longPressFast = false;
    controller.setPlaybackSpeed(_speed);
    _showToast(Icons.play_arrow_rounded, '恢复正常速度');
  }

  void _showToast(IconData icon, String text) {
    _toastTimer?.cancel();
    setState(() {
      _toastIcon = icon;
      _toastText = text;
    });
    _toastTimer = Timer(const Duration(milliseconds: 1000), () {
      if (mounted) setState(() => _toastIcon = null);
    });
  }

  // ------------------------- 全屏切换 -------------------------

  Future<void> _enterFullscreen() async {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    setState(() => _fullscreen = true);
    _scheduleHideControls();
  }

  Future<void> _exitFullscreen() async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (!mounted) return;
    setState(() => _fullscreen = false);
  }

  // ------------------------- 音频播放器 -------------------------

  /// 音频播放界面：封面图标 + 进度条 + 播放/暂停
  Widget _buildAudioPlayer(VideoPlayerController controller) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: controller,
          builder: (context, value, child) {
            final duration = value.duration;
            final position = value.position;
            final maxMs = duration.inMilliseconds > 0
                ? duration.inMilliseconds.toDouble()
                : 1.0;
            final posMs =
                position.inMilliseconds.toDouble().clamp(0.0, maxMs).toDouble();

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 160,
                  height: 160,
                  decoration: const BoxDecoration(
                    color: Color(0xFF1E1E1E),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.music_note_rounded,
                    size: 80,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  widget.entry.name,
                  style: const TextStyle(color: Colors.white, fontSize: 18),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 32),
                Slider(
                  value: posMs,
                  max: maxMs,
                  onChanged: (value) =>
                      controller.seekTo(Duration(milliseconds: value.round())),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatDuration(position),
                      style: const TextStyle(color: Colors.white60),
                    ),
                    Text(
                      _formatDuration(duration),
                      style: const TextStyle(color: Colors.white60),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                IconButton.filled(
                  iconSize: 56,
                  onPressed: () =>
                      value.isPlaying ? controller.pause() : controller.play(),
                  icon: Icon(
                    value.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// 时长格式化：mm:ss 或 h:mm:ss
  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
}
