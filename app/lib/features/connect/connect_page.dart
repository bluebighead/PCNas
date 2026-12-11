// 连接页：自动发现 / 扫码 / 手动输入地址，输入 PIN 完成登录。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nsd/nsd.dart' as nsd;

import '../../core/providers.dart';
import '../../core/utils.dart';
import 'scanner_page.dart';

/// 局域网中发现的 PC-NAS 设备
class _DiscoveredServer {
  const _DiscoveredServer({required this.name, required this.address});

  final String name;
  final String address;
}

class ConnectPage extends ConsumerStatefulWidget {
  const ConnectPage({super.key});

  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  late final TextEditingController _addressController;
  final _pinController = TextEditingController();
  final _pinFocusNode = FocusNode();
  bool _loading = false;
  String? _error;

  // 局域网自动发现状态
  nsd.Discovery? _discovery;
  final List<_DiscoveredServer> _servers = [];
  bool _discovering = false;
  Timer? _discoveryTimer;

  @override
  void initState() {
    super.initState();
    // 预填上次使用的服务器地址，方便快速重连
    _addressController = TextEditingController(
      text: ref.read(sessionProvider).baseUrl?.replaceFirst('http://', '') ?? '',
    );
    // 首帧后自动开始搜索局域网设备
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startDiscovery();
    });
  }

  @override
  void dispose() {
    _discoveryTimer?.cancel();
    // 页面销毁时只释放资源，不再刷新界面
    _stopDiscovery(notify: false);
    _addressController.dispose();
    _pinController.dispose();
    _pinFocusNode.dispose();
    super.dispose();
  }

  // ------------------------- 局域网自动发现 -------------------------

  /// 开始 mDNS 搜索（8 秒后自动停止）
  Future<void> _startDiscovery() async {
    if (_discovering) return;
    setState(() {
      _discovering = true;
      _servers.clear();
    });
    try {
      final discovery = await nsd.startDiscovery(
        '_pcnas._tcp',
        ipLookupType: nsd.IpLookupType.any,
      );
      if (!mounted) {
        await nsd.stopDiscovery(discovery);
        return;
      }
      _discovery = discovery;
      discovery.addListener(_onDiscoveryChanged);
      _onDiscoveryChanged();
      _discoveryTimer =
          Timer(const Duration(seconds: 8), () => _stopDiscovery());
    } catch (_) {
      // 不支持 mDNS 时不打扰用户，可手动输入地址
      if (mounted) setState(() => _discovering = false);
    }
  }

  /// 服务列表变化时刷新界面
  void _onDiscoveryChanged() {
    final discovery = _discovery;
    if (discovery == null || !mounted) return;

    final servers = <_DiscoveredServer>[];
    for (final service in discovery.services) {
      final port = service.port;
      final address = service.addresses?.isNotEmpty == true
          ? service.addresses!.first.address
          : service.host;
      if (port == null || address == null || address.isEmpty) continue;
      servers.add(
        _DiscoveredServer(
          name: service.name ?? 'PC-NAS',
          address: '$address:$port',
        ),
      );
    }
    setState(() {
      _servers
        ..clear()
        ..addAll(servers);
    });
  }

  /// 停止搜索，释放系统资源
  Future<void> _stopDiscovery({bool notify = true}) async {
    _discoveryTimer?.cancel();
    final discovery = _discovery;
    _discovery = null;
    if (discovery != null) {
      discovery.removeListener(_onDiscoveryChanged);
      try {
        await nsd.stopDiscovery(discovery);
      } catch (_) {
        // 忽略停止失败
      }
    }
    if (notify && mounted) setState(() => _discovering = false);
  }

  // ------------------------- 地址处理与登录 -------------------------

  /// 把地址填入输入框并聚焦到 PIN
  void _applyAddress(String address) {
    _addressController.text = address;
    setState(() => _error = null);
    _pinFocusNode.requestFocus();
  }

  /// 打开扫码页，识别成功后自动填入地址
  Future<void> _scanQrCode() async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScannerPage()),
    );
    if (!mounted || result == null) return;

    final address = parsePairingAddress(result);
    if (address == null) {
      setState(() => _error = '二维码内容无法识别，请扫描电脑配对页上的二维码');
      return;
    }
    _applyAddress(address);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已填入地址，请输入 PIN 码连接')),
    );
  }

  /// 规范化并校验用户输入的地址。
  /// 返回 (可用地址, 错误提示)，两者只会有一个非空。
  (String?, String?) _parseAddress(String input) {
    var text = input.trim();
    if (text.isEmpty) {
      return (null, '请输入电脑的 IP 地址，或点上方「扫描二维码」');
    }
    // 兼容中文输入法打出的全角冒号、句号与空格
    text = text.replaceAll('：', ':').replaceAll('。', '.').replaceAll(' ', '');
    if (!text.startsWith('http://') && !text.startsWith('https://')) {
      text = 'http://$text';
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) {
      return (null, '地址格式不正确，应类似 192.168.31.14:8848');
    }

    final host = uri.host;
    // 纯数字主机按 IPv4 校验：必须四段且每段 0-255，拦截 192.168.1.153.1 这类错误输入
    if (RegExp(r'^[0-9.]+$').hasMatch(host)) {
      final parts = host.split('.');
      final valid = parts.length == 4 &&
          parts.every((part) {
            final value = int.tryParse(part);
            return value != null && value >= 0 && value <= 255;
          });
      if (!valid) {
        return (null, 'IP 地址格式不正确：$host\n应为 192.168.x.x 这样的四段地址');
      }
    }

    if (!uri.hasPort) {
      return ('${uri.scheme}://$host:8848', null);
    }
    return ('${uri.scheme}://$host:${uri.port}', null);
  }

  /// 执行连接：ping 确认地址，再用 PIN 登录
  Future<void> _connect() async {
    final (address, addressError) = _parseAddress(_addressController.text);
    if (addressError != null) {
      setState(() => _error = addressError);
      return;
    }
    final pin = _pinController.text.trim();
    if (pin.isEmpty) {
      setState(() => _error = '请输入连接 PIN 码');
      return;
    }

    // 连接期间停掉发现，减少资源占用
    await _stopDiscovery();

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .login(baseUrl: address!, pin: pin);
      // 登录成功后，根组件会自动切换到文件浏览页
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 弹出连接帮助说明
  void _showHelp() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('如何连接'),
        content: const Text(
          '1. 在电脑上双击 server\\start_server.bat 启动服务\n'
          '2. 手机连接与电脑相同的 WiFi\n'
          '3. 三种方式任选：\n'
          '   · 从"局域网自动发现"里点选设备\n'
          '   · 点「扫描二维码」扫电脑配对页/启动窗口的二维码\n'
          '   · 手动输入启动窗口里显示的"手机访问"地址\n'
          '4. 输入 config.json 中的 PIN 码（默认 123456）\n\n'
          '如果无法连接，请在电脑上以管理员身份运行 '
          'server\\allow_firewall.bat 开放端口。\n'
          '配对页地址：在电脑浏览器打开 http://127.0.0.1:8848',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  // ------------------------- 界面 -------------------------

  /// 局域网自动发现卡片
  Widget _buildDiscoveryCard(ThemeData theme) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.wifi_find_rounded,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                const Expanded(child: Text('局域网自动发现')),
                if (_discovering)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  IconButton(
                    tooltip: '重新搜索',
                    visualDensity: VisualDensity.compact,
                    onPressed: _startDiscovery,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                  ),
              ],
            ),
            if (_servers.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _discovering ? '正在搜索局域网内的 PC-NAS…' : '未发现设备，可手动输入地址',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              )
            else
              ..._servers.map(
                (server) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.computer_rounded),
                  title: Text(server.name, maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  subtitle: Text(server.address),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                  onTap: () => _applyAddress(server.address),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.dns_rounded,
                    size: 64,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '连接到 PC-NAS',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '确保手机与电脑连接同一个 WiFi',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 20),
                  _buildDiscoveryCard(theme),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _scanQrCode,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('扫描电脑上的二维码'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _addressController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: '电脑地址',
                      hintText: '192.168.31.14:8848',
                      prefixIcon: Icon(Icons.computer_rounded),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _pinController,
                    focusNode: _pinFocusNode,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 12,
                    decoration: const InputDecoration(
                      labelText: 'PIN 码',
                      hintText: '默认 123456',
                      prefixIcon: Icon(Icons.password_rounded),
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                    onSubmitted: (_) => _loading ? null : _connect(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _loading ? null : _connect,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: _loading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('连接'),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _showHelp,
                    child: const Text('不会连接？查看说明'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
