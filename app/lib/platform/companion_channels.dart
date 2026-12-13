// 自研 companion/* 平台通道注册表（早前批次 平台缝）。
//
// 单一事实源：Dart 侧全部自研通道名 + 双平台实现状态。
// channel_contract_test 据此做双向静态契约：
//   ① lib/ 里出现的 MethodChannel('companion/...') 字面量必须登记在册
//      （新增通道忘登记/名字漂移即拦）；
//   ② 登记项的通道名必须在 Android Kotlin 源（app/android/**.kt）中出现
//      （原生侧删通道/改名即拦）。
// iOS 批次（D/E/F/G/H）落地 Swift 实现时在此更新 iosPlan/iosNote——
// 注册表即 iOS 适配进度账。
//
// 注意：插件自带通道（flutter_local_notifications / mobile_scanner 等）
// 不在此列——平台差异由插件自身解决，Dart 调用点不感知。

/// iOS 实现计划档位。
enum CompanionIosPlan {
  /// 待实现 Swift 对位（iosNote 标注目标批次与要点）。
  swift,

  /// iOS 不实现：调用点由 ZpCapabilities 门控隐藏，或通道调用按既有
  /// catch 语义降级（no-op）——iosNote 标注降级方式。
  notApplicable,
}

/// 一条自研通道的登记项。
class CompanionChannel {
  const CompanionChannel({
    required this.name,
    required this.androidOwner,
    required this.iosPlan,
    required this.iosNote,
  });

  /// 通道名（MethodChannel 构造参数原样，含 companion/ 前缀）。
  final String name;

  /// Android 实现位置（供人工对位；契约测试只校验通道名在 Kotlin 源）。
  final String androidOwner;

  /// iOS 计划档位。
  final CompanionIosPlan iosPlan;

  /// iOS 计划说明（目标批次 + 实现要点或降级方式）。
  final String iosNote;
}

/// 全部自研通道（与 lib/ 内 MethodChannel('companion/...') 字面量全集
/// 一一对应——channel_contract_test 双向钉死，两边谁多谁少都红）。
const kCompanionChannels = <CompanionChannel>[
  CompanionChannel(
    name: 'companion/notify',
    androidOwner: 'MainActivity.kt + ForegroundService.kt',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：本通道只承载 Android 特有语义降级（FGS 三方法 no-op 成功/manufacturer=Apple/设置跳转/insets=0——本地通知本体由 flutter_local_notifications Darwin 直做，见 notification_service）；'
        'startForeground/stopForeground/updateForeground 等 FGS 语义在 iOS '
        'no-op（supportsBackgroundKeepAlive=false，前台+对账档）',
  ),
  CompanionChannel(
    name: 'companion/sys_asr',
    androidOwner: 'SystemAsrPlugin.kt',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：SFSpeechRecognizer+AVAudioEngine，保持 isAvailable/'
        'start/stop/cancel/event 协议形态（1 分钟识别上限、音频会话中断处理）；'
        'Info.plist 需 NSSpeechRecognitionUsageDescription',
  ),
  CompanionChannel(
    name: 'companion/app_lock',
    androidOwner: 'AppLockPlugin.kt',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：LAContext.evaluatePolicy（deviceOwnerAuthentication）'
        '对位 requestSystemUnlock；setSecureFlag 降级为切换器遮罩或 no-op'
        '（supportsSecureFlag=false）',
  ),
  CompanionChannel(
    name: 'companion/share',
    androidOwner: 'MainActivity.kt',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：UIActivityViewController（iPhone 模态；iPad 需 '
        'popoverPresentationController 指定 sourceView——设备族若含 iPad 再议）',
  ),
  CompanionChannel(
    name: 'companion/appinfo',
    androidOwner: 'MainActivity.kt',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：NSBundle（CFBundleShortVersionString/CFBundleVersion）；后增 excludeFromiCloudBackup（目录整树出 iCloud 备份，Android 由 allowBackup=false 全局排除无对位）',
  ),
  CompanionChannel(
    name: 'companion/timezone',
    androidOwner: 'MainActivity.kt',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：TimeZone.current.identifier',
  ),
  CompanionChannel(
    name: 'companion/battery',
    androidOwner: 'MainActivity.kt',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：UIDevice（batteryLevel/batteryState）；电压/温度 iOS '
        '不可得返回 -1（battery_journal 已有 -1 守卫）',
  ),
  CompanionChannel(
    name: 'companion/surface',
    androidOwner: 'MainActivity.kt',
    iosPlan: CompanionIosPlan.notApplicable,
    iosNote: '已交付：Activity.recreate 无 iOS 等价（华为扫码黑屏专治），'
        'recreate 返回 false/no-op；帧看门狗按平台关闭（main.dart）',
  ),
  CompanionChannel(
    name: 'companion/test',
    androidOwner: 'MainActivity.kt',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：TestChannel.swift——'
        'getLaunchArgs 消费型+SceneDelegate 冷/热双路（shortcutItem 暂存/'
        '推送）；动作值对齐 shortcuts.xml（new_task/last_session）；'
        '模拟器自动化缝（pairingUrl 注入）iOS 不提供、字段恒空',
  ),
  CompanionChannel(
    name: 'companion/update',
    androidOwner: 'MainActivity.kt',
    iosPlan: CompanionIosPlan.notApplicable,
    iosNote: 'iOS 永不实现（无安装包侧装）；入口由 supportsSelfUpdate '
        '门控隐藏（settings 两行 + 启动检查），通道调用点不可达',
  ),
  CompanionChannel(
    name: 'companion/hms_asr',
    androidOwner: '维护者私包原生实现（按构建配置挂载；公开树不含该引擎）',
    iosPlan: CompanionIosPlan.notApplicable,
    iosNote: 'iOS 永不编译 HMS（无对应源集，VOICE_HMS 仅 Android 注入）；'
        'hmsVoiceConfigured 在 iOS 恒 false，语音自动走 sys_asr',
  ),
  CompanionChannel(
    name: 'companion/window',
    androidOwner: 'MainActivity.kt',
    iosPlan: CompanionIosPlan.notApplicable,
    iosNote: 'isMultiWindow（orientation-unlock-1 方向闸分屏检测）：iOS 无 '
        'Android 式 multi-window 概念（iPhone 恒 false；iPad Split View 下 '
        '方向本就交还系统）——调用点按 catch 降级 false=非分屏，闸正常工作',
  ),
  CompanionChannel(
    name: 'companion/pdf',
    androidOwner: 'PdfRendererPlugin.kt（iOS 对位=PdfChannel.swift）',
    iosPlan: CompanionIosPlan.swift,
    iosNote: '已交付：PDFKit 逐页光栅化（PdfChannel.swift）；会话附件与工作流 '
        'PDF 均由 supportsInAppPdfPreview 门控进入应用内预览，失败可分享降级',
  ),
];
