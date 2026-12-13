import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:webview_flutter/webview_flutter.dart';

import '../core/localized_text.dart';
import '../core/theme.dart';
import '../core/webview_errors.dart';
import '../state/app_state_scope.dart';
import '../state/ui_prefs.dart';
import '../transport/marketing_client.dart';

/// 仅允许本地文档内部地址；SDK 的子资源/XHR 由页面 CSP 单独收窄。
bool isMarketingCaptchaNavigationAllowed(Uri? uri) {
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  return scheme == 'about' || scheme == 'data' || scheme == 'blob';
}

/// 诊断日志净化：令牌/证明形态的长串（≥40 个 base64/十六进制类字符）
/// 一律打码并截断到 300 字符——证明材料不得进入日志。网址先收敛为
/// 「协议+主机+路径」（丢弃查询串）并保护起来，避免 CSP/加载类诊断信息
/// 被整段打码。
@visibleForTesting
String redactCaptchaLog(String raw) {
  final urls = <String>[];
  // 字符类里的引号/右中括号用 \xHH 转义写，避免与 Dart 字符串定界符及
  // 正则类语法相互干扰。
  final tokenized = raw.replaceAllMapped(
    RegExp(r'https?://[^\s\x22\x27<>)\x5D]+'),
    (m) {
      final uri = Uri.tryParse(m.group(0)!);
      urls.add(
        uri == null ? '<url>' : '${uri.scheme}://${uri.host}${uri.path}',
      );
      return '\u0001${urls.length - 1}\u0001';
    },
  );
  final redacted = tokenized
      .replaceAll(RegExp(r'[A-Za-z0-9+/=_.-]{40,}'), '<redacted>')
      .replaceAllMapped(
        RegExp(
          r'(captchaVerifyParam[\x22\x27]?\s*[:=]\s*[\x22\x27]?)[^\x22\x27,}\s]+',
          caseSensitive: false,
        ),
        (m) => '${m.group(1)}<redacted>',
      );
  final restored = redacted.replaceAllMapped(
    RegExp('\u0001(\\d+)\u0001'),
    (m) => urls[int.parse(m.group(1)!)],
  );
  return restored.length > 300 ? '${restored.substring(0, 300)}…' : restored;
}

String _cssColor(Color color) {
  final argb = color.toARGB32().toRadixString(16).padLeft(8, '0');
  return '#${argb.substring(2)}';
}

/// 生成隔离的验证码宿主页。配置均经客户端白名单校验，再用 JSON 字面量
/// 注入 JS；本页没有 JWT，也不使用官方账号域作为 baseUrl。
@visibleForTesting
String buildMarketingCaptchaHtml(
  MarketingCaptchaConfig config, {
  required String language,
  required String verifyingText,
  required Color background,
  required Color foreground,
}) {
  final region = jsonEncode(config.region);
  final prefix = jsonEncode(config.prefix);
  final sceneId = jsonEncode(config.sceneId);
  // 官方 Qzt 归一：zh-CN→cn，其余实际界面语言→en（本应用仅中英）。
  final lang = jsonEncode(language == 'zh-CN' ? 'cn' : 'en');
  final verifying = jsonEncode(verifyingText);
  // connect-src 放行 data:/blob:：真机 2026-11-27 实证 SDK 会 fetch 一张
  // data: 图片（被旧 CSP 拦截并报错；放行以贴近官方宿主环境）。
  const csp =
      "default-src 'none'; "
      "script-src 'unsafe-inline' 'unsafe-eval' blob: https://o.alicdn.com "
      "https://g.alicdn.com https://x.alicdn.com; "
      "style-src 'unsafe-inline' https://*.aliyuncs.com https://*.alicdn.com; "
      "img-src data: blob: https://*.aliyuncs.com https://*.alicdn.com; "
      "font-src data: https://*.alicdn.com; "
      "connect-src data: blob: https://*.aliyuncs.com https://*.alicdn.com; "
      "frame-src data: blob: https://*.aliyuncs.com https://*.alicdn.com; "
      "base-uri 'none'; form-action 'none'; object-src 'none'";
  return '''<!DOCTYPE html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="$csp">
<style>
html,body{margin:0;min-height:100%;background:${_cssColor(background)};color:${_cssColor(foreground)};font-family:sans-serif}
#status{position:fixed;left:20px;right:20px;top:42%;text-align:center;font-size:15px;line-height:1.6}
#zcode-aliyun-captcha-container{position:fixed;left:0;top:0;z-index:2147483647;width:0;height:0;overflow:visible}
#zcode-aliyun-captcha-element{position:absolute;left:0;top:0;width:0;height:0;overflow:visible}
#zcode-aliyun-captcha-button{position:fixed;left:50%;top:50%;width:1px;height:1px;border:0;padding:0;opacity:0;transform:translate(-50%,-50%)}
</style></head><body>
<div id="status"></div>
<div id="zcode-aliyun-captcha-container" aria-hidden="true">
<div id="zcode-aliyun-captcha-element"></div>
<button id="zcode-aliyun-captcha-button" type="button" tabindex="-1" aria-hidden="true"></button>
</div>
<script>
(function(){
'use strict';
var completed=false,interactiveStarted=false;
document.getElementById('status').textContent=$verifying;
window.AliyunCaptchaConfig={region:$region,prefix:$prefix};
function post(event,data){
  if(completed||!window.ZCodeCaptcha)return;
  var payload={event:event};if(data)Object.keys(data).forEach(function(k){payload[k]=data[k]});
  window.ZCodeCaptcha.postMessage(JSON.stringify(payload));
}
function paramOf(value){
  if(typeof value==='string')return value.trim();
  if(!value||typeof value!=='object')return '';
  var p=value.captchaVerifyParam||value.CaptchaVerifyParam;
  return typeof p==='string'?p.trim():'';
}
function terminalPass(value){
  if(!value||typeof value!=='object')return false;
  return (value.success===true&&value.verifyResult===true)||value.verifyCode==='T006'||value.VerifyCode==='T006';
}
function codeOf(value){
  if(!value||typeof value!=='object')return '';
  return value.verifyCode||value.VerifyCode||value.code||value.Code||'';
}
function succeed(value){
  var param=paramOf(value);
  if(completed)return;
  if(!param){post('error',{code:'MISSING_PARAM'});return}
  completed=true;
  if(window.ZCodeCaptcha)window.ZCodeCaptcha.postMessage(JSON.stringify({event:'success',param:param}));
}
function showInteractive(){
  if(completed||interactiveStarted)return;
  interactiveStarted=true;post('interactive');
  document.getElementById('status').textContent='';
  document.getElementById('zcode-aliyun-captcha-button').click();
}
function failed(value){
  var code=codeOf(value),param=paramOf(value);
  if(terminalPass(value)&&param){succeed(param);return}
  // 官方：终态通过但参数暂缺时等待 deferred success，不主动再开挑战。
  if(terminalPass(value))return;
  if(value&&value.success===true&&value.verifyResult===false&&(!code||code==='F015')){
    showInteractive();return;
  }
  post('error',{code:String(code||'VERIFY_FAILED')});
}
function start(instance){
  post('ready');
  window.setTimeout(function(){
    if(completed)return;
    try{
      if(typeof instance.startTracelessVerification==='function'){
        instance.startTracelessVerification();
      }else{showInteractive()}
    }catch(e){showInteractive()}
  },2000);
}
window.zcodeCaptchaScriptLoaded=function(){
  try{
    if(typeof window.initAliyunCaptcha!=='function'){post('error',{code:'SDK_UNAVAILABLE'});return}
    window.AliyunCaptchaConfig={region:$region,prefix:$prefix};
    window.initAliyunCaptcha({
      SceneId:$sceneId,region:$region,prefix:$prefix,mode:'popup',language:$lang,
      showErrorTip:false,element:'#zcode-aliyun-captcha-element',button:'#zcode-aliyun-captcha-button',
      getInstance:start,success:succeed,fail:failed,
      onError:function(e){post('error',{code:String(codeOf(e)||'SDK_ERROR')})}
    });
  }catch(e){post('error',{code:'INIT_FAILED'})}
};
})();
</script>
<script src="https://o.alicdn.com/captcha-frontend/aliyunCaptcha/AliyunCaptcha.js" async onload="zcodeCaptchaScriptLoaded()" onerror="if(window.ZCodeCaptcha)ZCodeCaptcha.postMessage(JSON.stringify({event:'error',code:'SCRIPT_LOAD'}))"></script>
</body></html>''';
}

/// 官方阿里云验证码 2.0 宿主：无感优先，SDK 要求升级时展示可见挑战。
/// 路由返回一次性 [MarketingCaptchaProof]；用户返回/取消则返回 null。
class MarketingCaptchaPage extends StatefulWidget {
  const MarketingCaptchaPage({
    super.key,
    required this.config,
    required this.language,
  });

  final MarketingCaptchaConfig config;
  final String language;

  @visibleForTesting
  static bool debugDisableWebView = false;

  @override
  State<MarketingCaptchaPage> createState() => _MarketingCaptchaPageState();
}

class _MarketingCaptchaPageState extends State<MarketingCaptchaPage> {
  WebViewController? _controller;
  UiPrefs? _uiPrefs;
  Timer? _initTimer;
  Timer? _overallTimer;
  bool _completed = false;
  bool _interactive = false;
  String? _error;

  bool get _welfareEnabled => _uiPrefs?.welfareEnabled ?? true;

  void _onPrefsChanged() {
    if (!_welfareEnabled) {
      _abortDisabled();
    }
  }

  void _detachPrefsAndTimers() {
    _initTimer?.cancel();
    _overallTimer?.cancel();
    _uiPrefs?.removeListener(_onPrefsChanged);
  }

  void _abortDisabled({bool deferToPostFrame = false}) {
    if (_completed) return;
    _completed = true;
    _detachPrefsAndTimers();
    if (!deferToPostFrame) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
        Navigator.of(context).pop(null);
      }
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
        Navigator.of(context).pop(null);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextPrefs = AppStateScope.maybeOf(context)?.uiPrefs;
    if (!_completed && !identical(_uiPrefs, nextPrefs)) {
      _uiPrefs?.removeListener(_onPrefsChanged);
      _uiPrefs = nextPrefs;
      _uiPrefs?.addListener(_onPrefsChanged);
    }
    if (!_welfareEnabled) {
      _abortDisabled(deferToPostFrame: true);
      return;
    }
    if (_controller != null) return;
    if (MarketingCaptchaPage.debugDisableWebView) {
      _error = 'WebView unavailable in this environment';
      return;
    }
    try {
      final controller = WebViewController();
      controller
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(context.colors.background)
        ..setOnConsoleMessage(
          (m) => _log('console ${m.level.name} ${redactCaptchaLog(m.message)}'),
        )
        ..addJavaScriptChannel('ZCodeCaptcha', onMessageReceived: _onMessage)
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) =>
                isMarketingCaptchaNavigationAllowed(Uri.tryParse(request.url))
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
            onWebResourceError: (error) {
              if (isFatalWebViewMainFrameError(
                error.errorCode,
                error.isForMainFrame,
              )) {
                _showError('WEBVIEW_${error.errorCode}');
              }
            },
          ),
        );
      _controller = controller;
      _load();
    } catch (_) {
      // 真实构造/平台通道失败也必须进入可退出的原生降级页。
      _error = 'WEBVIEW_UNAVAILABLE';
    }
  }

  void _load() {
    final controller = _controller;
    if (controller == null || _completed || !_welfareEnabled) return;
    _log(
      '加载验证页 region=${widget.config.region} '
      'prefix=${widget.config.prefix} scene=${widget.config.sceneId} '
      'lang=${widget.language}',
    );
    _initTimer?.cancel();
    _overallTimer?.cancel();
    _initTimer = Timer(const Duration(seconds: 10), () {
      _showError('INIT_TIMEOUT');
    });
    _overallTimer = Timer(const Duration(seconds: 120), () {
      _showError('VERIFY_TIMEOUT');
    });
    unawaited(
      controller
          .loadHtmlString(
            buildMarketingCaptchaHtml(
              widget.config,
              language: widget.language,
              verifyingText: tr('正在进行安全验证…'),
              background: context.colors.background,
              foreground: context.colors.foregroundSubtle,
            ),
          )
          .catchError((Object _) {
            _showError('WEBVIEW_LOAD');
          }),
    );
  }

  void _onMessage(JavaScriptMessage message) {
    if (_completed || message.message.length > 70000) return;
    final dynamic decoded;
    try {
      decoded = jsonDecode(message.message);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    switch (decoded['event']) {
      case 'ready':
        _log('SDK 就绪');
        _initTimer?.cancel();
      case 'interactive':
        _log('需要交互挑战');
        // 错误态之后的迟到事件不得清错误且留下无总超时的页面。
        if (mounted && !_interactive && _error == null) {
          setState(() {
            _interactive = true;
          });
        }
      case 'success':
        final raw = decoded['param'];
        if (raw is! String) return;
        // 只记长度——proof 本体不进日志。
        _log('验证通过 proof 长度=${raw.length}');
        if (raw.length > 65536) {
          _showError('PROOF_TOO_LARGE');
          return;
        }
        if (raw.trim().isNotEmpty) {
          _succeed(raw.trim());
        }
      case 'error':
        final code = decoded['code'];
        _showError(code is String && code.length <= 64 ? code : 'SDK_ERROR');
    }
  }

  void _showError(String code) {
    if (_completed || !mounted) return;
    _log('错误 $code');
    _initTimer?.cancel();
    _overallTimer?.cancel();
    setState(() => _error = code);
  }

  /// 诊断日志（marketing-native-captcha-2 真机取证）：只记阶段、错误码与
  /// 长度，不记 proof；控制台输出经 [redactCaptchaLog] 打码。
  void _log(String line) {
    // ignore: avoid_print
    print('[marketing] [captcha] $line');
  }

  void _succeed(String param) {
    if (_completed || !mounted || !_welfareEnabled) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _completed = true;
    _detachPrefsAndTimers();
    Navigator.of(context).pop(
      MarketingCaptchaProof(verifyParam: param, region: widget.config.region),
    );
  }

  void _retry() {
    if (_completed || !_welfareEnabled) return;
    setState(() {
      _error = null;
      _interactive = false;
    });
    _load();
  }

  @override
  void dispose() {
    _uiPrefs?.removeListener(_onPrefsChanged);
    _initTimer?.cancel();
    _overallTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final error = _error;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _completed = true;
          _detachPrefsAndTimers();
        }
      },
      child: Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(tr('安全验证')),
      ),
      body: controller == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.web_asset_off_outlined,
                        size: 40,
                        color: context.colors.foregroundSubtle,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        tr('安全验证不可用'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppType.uiLg,
                          fontWeight: FontWeight.w600,
                          color: context.colors.foreground,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr('当前设备无法打开网页组件，请返回后重试。'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          height: 1.5,
                          color: context.colors.foregroundSubtle,
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        key: const ValueKey('marketing-captcha-back'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: context.colors.foreground,
                          side: BorderSide(
                            color: context.colors.foregroundSubtle,
                          ),
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back, size: 18),
                        label: Text(tr('返回')),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : Stack(
              children: [
                WebViewWidget(controller: controller),
                if (error != null)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.all(24),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: context.colors.card,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        border: Border.all(color: context.colors.border),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            tr('安全验证未完成，请重试'),
                            style: TextStyle(color: context.colors.warning),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            error,
                            translate: false,
                            style: TextStyle(
                              fontSize: AppType.uiCaption,
                              color: context.colors.foregroundSubtle,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            key: const ValueKey('marketing-captcha-retry'),
                            onPressed: _retry,
                            child: Text(tr('重新验证')),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
      ),
    );
  }
}
