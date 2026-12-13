// 对抗审查发现：Dart 侧 invokeMethod 的方法名必须与原生 when 分支
// 一一对应——通道名/方法名错配在运行时表现为 MissingPluginException 被
// catch 吞掉（应用内更新"永远已是最新"事故）。本测试静态解析两侧源码
// 做契约断言（android_manifest_guard 同族静态守卫先例）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/platform/companion_channels.dart';

void main() {
  late final String updateFlow;
  late final String mainActivity;

  setUpAll(() {
    updateFlow = File('lib/ui/update_flow.dart').readAsStringSync();
    mainActivity = File(
      'android/app/src/main/kotlin/com/zpocket/mobile/MainActivity.kt',
    ).readAsStringSync();
  });

  test('update_flow 对 companion/update 的每个 _invoke 都有原生分支', () {
    // 抓 _invoke<...>('name') 形态。
    final invoked = RegExp(r"_invoke<[^>]*>\('(\w+)'")
        .allMatches(updateFlow)
        .map((m) => m.group(1)!)
        .toSet();
    expect(invoked, isNotEmpty, reason: '解析失败会让本守卫失效');

    // Kotlin companion/update 的 when 分支名。
    final updateBlock = _channelBlock(mainActivity, 'companion/update');
    expect(updateBlock, isNotNull, reason: 'companion/update 通道缺失');
    final nativeMethods = RegExp(r'"(\w+)"\s*->')
        .allMatches(updateBlock!)
        .map((m) => m.group(1)!)
        .toSet();

    final missing = invoked.difference(nativeMethods);
    expect(
      missing,
      isEmpty,
      reason: 'Dart 调用 ${missing.toList()} 在原生 companion/update 无分支'
          '——运行时 MissingPluginException 不得被吞',
    );
  });

  test('update_flow 的版本号读取走 companion/appinfo（不再错调 update 通道）', () {
    expect(
      updateFlow.contains("invokeMethod<Map<dynamic, dynamic>>('get')"),
      isTrue,
      reason: '版本号必须走 appinfo.get（对抗审查修复点）',
    );
    expect(
      updateFlow.contains("'appVersion'"),
      isFalse,
      reason: 'companion/update 无 appVersion 方法——不得回退错误调用',
    );
  });

  test('artifact_share 的 shareFile 调用有原生分支（早前批次）', () {
    final shareSrc = File('lib/core/artifact_share.dart').readAsStringSync();
    expect(shareSrc.contains('companion/share'), isTrue,
        reason: '解析失败会让本守卫失效');
    // Kotlin companion/share 的 shareFile 分支。
    final shareBlock = _channelBlock(mainActivity, 'companion/share');
    expect(shareBlock, isNotNull, reason: 'companion/share 通道缺失');
    expect(shareBlock!.contains('"shareFile"'), isTrue,
        reason: 'shareFile 方法在 companion/share 无分支');
  });

  test('app_lock/system_inset 的通道调用也有原生分支', () {
    final lockSrc = File('lib/core/app_lock.dart').readAsStringSync();
    final insetSrc = File('lib/core/system_inset.dart').readAsStringSync();
    final notifyBlock = _channelBlock(mainActivity, 'companion/notify');
    expect(notifyBlock, isNotNull);

    // app_lock.dart: companion/app_lock 的 requestSystemUnlock/setSecureFlag。
    final lockInvoked =
        RegExp(r"invokeMethod<\w+>\('(\w+)'\)").allMatches(lockSrc).map((m) => m.group(1)!);
    // app_lock 通道在 AppLockPlugin.kt。
    final pluginSrc = File(
      'android/app/src/main/kotlin/com/zpocket/mobile/AppLockPlugin.kt',
    ).readAsStringSync();
    final pluginMethods =
        RegExp(r'"(\w+)"\s*->').allMatches(pluginSrc).map((m) => m.group(1)!).toSet();
    for (final m in lockInvoked) {
      if (m == 'systemInsetChanged') continue; // 反向推送（原生→Dart）。
      expect(
        pluginMethods.contains(m),
        isTrue,
        reason: 'app_lock 调用 $m 在 AppLockPlugin 无分支',
      );
    }

    // system_inset: currentSystemInset/systemInsetChanged 在 notify 块。
    for (final m in ['currentSystemInset']) {
      expect(
        notifyBlock!.contains('"$m"'),
        isTrue,
        reason: 'system_inset 调用 $m 在 companion/notify 无分支',
      );
    }
    expect(insetSrc.contains('refreshSystemInset'), isTrue);

    // pdf_preview_client: companion/pdf 的 open/renderPage/close 在 PdfRendererPlugin.kt。
    final pdfClientSrc = File('lib/core/pdf_preview_client.dart').readAsStringSync();
    final pdfPluginSrc = File(
      'android/app/src/main/kotlin/com/zpocket/mobile/PdfRendererPlugin.kt',
    ).readAsStringSync();
    final pdfMethods =
        RegExp(r'"(\w+)"\s*->').allMatches(pdfPluginSrc).map((m) => m.group(1)!).toSet();
    for (final m in ['open', 'renderPage', 'close']) {
      expect(
        pdfClientSrc.contains("'$m'"),
        isTrue,
        reason: 'pdf_preview_client 应调用 $m',
      );
      expect(
        pdfPluginSrc.contains('"$m"') && pdfMethods.contains(m),
        isTrue,
        reason: 'PdfRendererPlugin.kt 缺少 $m 分支',
      );
    }
    // iOS 对位：Swift 方法与载荷键必须与 Android 同源契约一致。
    final pdfIosSrc = File('ios/Runner/PdfChannel.swift').readAsStringSync();
    for (final m in ['open', 'renderPage', 'close']) {
      expect(
        pdfIosSrc.contains('case "$m"'),
        isTrue,
        reason: 'PdfChannel.swift 缺少 $m 分支',
      );
    }
    for (final key in ['handle', 'pageCount', 'encrypted']) {
      expect(
        pdfIosSrc.contains('"$key"'),
        isTrue,
        reason: 'PdfChannel.swift 应产出键/错误码 $key',
      );
    }
    expect(
      File('ios/Runner/AppDelegate.swift')
          .readAsStringSync()
          .contains('PdfChannel.attach(messenger: messenger)'),
      isTrue,
      reason: 'PDFKit 通道未注册时调用会 MissingPluginException',
    );

    expect(
      pdfIosSrc.contains('format.scale = 1') &&
          pdfIosSrc.contains('UIGraphicsImageRenderer(size: size, format: format)'),
      isTrue,
      reason: 'iOS 必须按 1 倍真实像素渲染，不能用设备 scale 突破像素上限',
    );
    expect(
      pdfIosSrc.contains('page.thumbnail(of: size, for: .mediaBox)') &&
          pdfIosSrc.contains('rotation == 90 || rotation == 270'),
      isTrue,
      reason: '旋转 PDF 交给 PDFKit thumbnail 并交换宽高，禁止未旋转 CTM 裁切',
    );
    final thumbnailAt = pdfIosSrc.indexOf(
      'page.thumbnail(of: size, for: .mediaBox)',
    );
    final rendererAt = pdfIosSrc.indexOf(
      'UIGraphicsImageRenderer(size: size, format: format)',
    );
    expect(
      thumbnailAt >= 0 &&
          rendererAt >= 0 &&
          thumbnailAt < rendererAt &&
          pdfIosSrc.contains('throw NSError(domain: "PdfChannel", code: 2)'),
      isTrue,
      reason: '退化页（缩略图尺寸为 0）必须明确报错，不能静默回一张全白图',
    );

    // ⑳ 载荷键与错误码双向契约（防 Kotlin 改键名而 Dart 假桩测试照绿）
    for (final key in ['handle', 'pageCount', 'encrypted']) {
      expect(
        pdfClientSrc.contains("'$key'"),
        isTrue,
        reason: 'pdf_preview_client 应消费键/错误码 $key',
      );
      expect(
        pdfPluginSrc.contains('"$key"'),
        isTrue,
        reason: 'PdfRendererPlugin.kt 应产出键/错误码 $key',
      );
    }
    expect(
      pdfPluginSrc.contains('fun closeAll('),
      isFalse,
      reason: 'M5：MainActivity 已按 bindGeneration 隔离，不得残留无调用死代码 closeAll',
    );
  });

  group('companion 通道注册表（早前批次 平台缝）', () {
    test('注册表与 lib/ 通道字面量双向一致（防漂移）', () {
      final literals = <String>{};
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final src = entity.readAsStringSync();
        for (final m in RegExp(
          // [a-z_]+ 收紧：文档注释里的 MethodChannel('companion/...')
          // 形态（platform/companion_channels.dart 自述）不入账。
          r"MethodChannel\('(companion/[a-z_]+)'\)",
        ).allMatches(src)) {
          literals.add(m.group(1)!);
        }
      }
      expect(literals, isNotEmpty, reason: '解析失败会让本守卫失效');
      final registered = kCompanionChannels.map((c) => c.name).toSet();
      expect(
        registered.length,
        kCompanionChannels.length,
        reason: '注册表通道名重复',
      );
      final unregistered = literals.difference(registered);
      expect(
        unregistered,
        isEmpty,
        reason: 'lib/ 出现未登记通道 $unregistered——新通道必须登记进 '
            'platform/companion_channels.dart（含 iOS 计划）',
      );
      final stale = registered.difference(literals);
      expect(
        stale,
        isEmpty,
        reason: '注册表登记但 lib/ 已无调用点（陈旧条目）：$stale——通道'
            '退役须同步清理注册表',
      );
    });

    test('注册表通道名必须在 Android Kotlin 源出现（原生侧删改即拦）', () {
      // 公树 HMS 剥离形态（strip_public_hms 删除 android/app/src/voiceHms）：
      // Dart 侧 companion/hms_asr 客户端保留但默认关闭（VOICE_HMS=false），
      // 原生载体 HmsAsrPlugin.kt 不在场属预期，跳过该通道断言。私库该
      // 目录在场，断言照旧全量（原生侧删改仍即时拦下）。
      final voiceHmsPresent =
          Directory('android/app/src/voiceHms').existsSync();
      final kt = StringBuffer();
      for (final entity
          in Directory('android/app/src').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.kt')) continue;
        kt.writeln(entity.readAsStringSync());
      }
      final text = kt.toString();
      expect(text, isNotEmpty, reason: '解析失败会让本守卫失效');
      for (final ch in kCompanionChannels) {
        if (!voiceHmsPresent && ch.name == 'companion/hms_asr') continue;
        expect(
          text.contains('"${ch.name}"'),
          isTrue,
          reason: '${ch.name} 未在 Android Kotlin 源出现——原生侧删通道/'
              '改名须同步注册表（双向契约）',
        );
      }
    });
  });
}

String? _channelBlock(String source, String channelName) {
  // 取最后一次出现（通道名可能先出现在局部变量/listener 处，handler 注册在后）。
  final i = source.lastIndexOf('"$channelName"');
  if (i < 0) return null;
  // 取通道注册点到下一个 MethodChannel 注册或 3000 字符。
  final tail = source.substring(i);
  final next = tail.indexOf('MethodChannel(', 10);
  return next > 0 ? tail.substring(0, next) : tail.substring(0, 3000);
}
