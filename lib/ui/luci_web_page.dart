import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 内嵌打开 LuCI 服务管理页面。
///
/// 传入站点根地址与已登录会话 sid，尽力注入 sysauth cookie 以复用登录态；
/// 注入失败或未登录时，LuCI 会显示登录页，用户输入一次即可。
class LuciWebPage extends StatefulWidget {
  const LuciWebPage({
    super.key,
    required this.baseUrl,
    required this.luciPath,
    required this.title,
    this.sessionId,
  });

  final String baseUrl;
  final String luciPath;
  final String title;
  final String? sessionId;

  @override
  State<LuciWebPage> createState() => _LuciWebPageState();
}

class _LuciWebPageState extends State<LuciWebPage> {
  late final WebViewController _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => _setLoading(true),
          onPageFinished: (_) => _setLoading(false),
          onWebResourceError: (error) {
            if (!mounted) return;
            setState(() => _error = error.description);
          },
        ),
      );
    _prepareAndLoad();
  }

  void _setLoading(bool value) {
    if (!mounted) return;
    setState(() => _loading = value);
  }

  Future<void> _prepareAndLoad() async {
    final sid = widget.sessionId;
    if (sid != null && sid.isNotEmpty) {
      // 尽力注入 LuCI 登录 cookie（不同固件 cookie 名/路径可能不同，失败不影响加载）。
      try {
        final uri = Uri.parse(widget.baseUrl);
        final manager = WebViewCookieManager();
        await manager.setCookie(
          WebViewCookie(name: 'sysauth', value: sid, domain: uri.host),
        );
      } on Object {
        // 忽略：让用户在新版 LuCI 登录页手动登录一次。
      }
    }
    final path = widget.luciPath.trim().isEmpty
        ? 'cgi-bin/luci'
        : 'cgi-bin/luci/${widget.luciPath}';
    final url = '${widget.baseUrl}/$path';
    try {
      await _controller.loadRequest(Uri.parse(url));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '刷新',
            onPressed: _prepareAndLoad,
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_error != null && !_loading)
            Positioned.fill(
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded,
                        size: 48, color: Colors.orange),
                    const SizedBox(height: 12),
                    Text('页面加载失败：${_error}', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _prepareAndLoad();
                      },
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
