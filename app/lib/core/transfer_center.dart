// 传输中心：统一记录上传/下载任务的状态与进度，供传输页展示。
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 传输类型
enum TransferKind { upload, download }

/// 传输状态
enum TransferStatus { running, success, failed, cancelled }

/// 单个传输任务
class TransferTask {
  const TransferTask({
    required this.id,
    required this.name,
    required this.kind,
    required this.progress,
    required this.status,
    required this.note,
    this.localPath,
  });

  final String id;
  final String name;
  final TransferKind kind;

  /// 0~1；null 表示总大小未知
  final double? progress;
  final TransferStatus status;

  /// 附加说明：目标目录、保存位置或错误信息
  final String note;

  /// 下载完成后在手机上的实际路径（用于直接打开）
  final String? localPath;

  TransferTask copyWith({
    double? progress,
    TransferStatus? status,
    String? note,
    String? localPath,
  }) {
    return TransferTask(
      id: id,
      name: name,
      kind: kind,
      progress: progress ?? this.progress,
      status: status ?? this.status,
      note: note ?? this.note,
      localPath: localPath ?? this.localPath,
    );
  }
}

/// 传输任务列表（本次运行期间有效）
class TransferCenter extends Notifier<List<TransferTask>> {
  int _seq = 0;

  @override
  List<TransferTask> build() => [];

  /// 新建任务，返回任务 id
  String start({
    required String name,
    required TransferKind kind,
    required String note,
  }) {
    final id = '${DateTime.now().microsecondsSinceEpoch}_${_seq++}';
    state = [
      TransferTask(
        id: id,
        name: name,
        kind: kind,
        progress: 0,
        status: TransferStatus.running,
        note: note,
      ),
      ...state,
    ];
    return id;
  }

  /// 更新进度
  void updateProgress(String id, double? progress) {
    _patch(id, (task) => task.copyWith(progress: progress));
  }

  /// 标记成功
  void complete(String id, {String? note, String? localPath}) {
    _patch(
      id,
      (task) => task.copyWith(
        status: TransferStatus.success,
        progress: 1,
        note: note ?? task.note,
        localPath: localPath,
      ),
    );
  }

  /// 标记失败
  void fail(String id, String message) {
    _patch(
      id,
      (task) => task.copyWith(
        status: TransferStatus.failed,
        note: message,
      ),
    );
  }

  /// 标记取消/跳过
  void cancel(String id, {String? note}) {
    _patch(
      id,
      (task) => task.copyWith(
        status: TransferStatus.cancelled,
        note: note ?? task.note,
      ),
    );
  }

  /// 清空已结束的任务
  void clearFinished() {
    state = state
        .where((task) => task.status == TransferStatus.running)
        .toList();
  }

  void _patch(String id, TransferTask Function(TransferTask) update) {
    state = [
      for (final task in state)
        if (task.id == id) update(task) else task,
    ];
  }
}

final transferCenterProvider =
    NotifierProvider<TransferCenter, List<TransferTask>>(TransferCenter.new);
