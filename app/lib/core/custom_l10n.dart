part of 'l10n.dart';

/// 手机端特有文案的审校翻译。无官方对应时保持桌面术语一致，不冒充官方原文。
const _customEn = <String, String>{

  // l10n 补全批 3（2026-11-13）：tr() 扫描开启后的余量清零。
  '1 秒': '1s',
  '上一个匹配项': 'Previous match',
  '上一题': 'Previous question',
  '上下文来源': 'Context source',
  '下一个匹配项': 'Next match',
  '丢弃暂存消息': 'Discard queued message',
  '任务内查找': 'Find in task',
  '加载失败：': 'Load failed: ',
  '名称': 'Name',
  '复制代码': 'Copy code',
  '工作区尚未打开，请稍后重试': 'Workspace not open yet — try again later',
  '工具白名单（逗号分隔，留空=全部）': 'Tool allowlist (comma-separated, empty = all)',
  '描述（一句话）': 'Description (one line)',
  '搜索任务': 'Search tasks',
  '更多': 'More',
  '最大轮数（可选）': 'Max rounds (optional)',
  '未授予麦克风权限（设置→应用/权限）': 'Microphone permission not granted (Settings → Apps → Permissions)',
  '正在切换电脑或工作区，请稍后重试': 'Switching computer or workspace — try again later',
  '电脑连接已关闭，请重新连接': 'Computer connection closed — reconnect',
  '立即发送': 'Send now',
  '补充指示或调整方向…': 'Add instructions or adjust direction…',

  // 更新源选择（2026-11-13）。
  '更新源': 'Update source',
  '自建': 'Self-hosted',
  '自动=测速择优：国内走自建服务器，海外走 GitHub': 'Auto = fastest by probe: self-hosted server in CN, GitHub elsewhere',
  // l10n 补全批 2（2026-11-13）：批量保存/预览新功能文案。
  '全部保存到下载目录': 'Save all to Downloads',
  '正在批量保存…': 'Batch saving…',
  '未保存任何文件': 'Nothing was saved',
  '已取消': 'Cancelled',
  '失败 {n} 个': '{n} failed',
  // l10n 补全批（2026-11-13 评审）：lib/ui 内 Text() 中文直出但词典
  // 缺失的 52 条（tools/l10n_missing.py 提取）。
  '上下文容量': 'Context capacity',
  '停止': 'Stop',
  '先规划再动手，可与权限档并行；随下条消息生效': 'Plan first, then act — runs alongside the permission mode and takes effect with the next message',
  '先连接工作区后才能刷新归档列表': 'Connect to the workspace before refreshing the archive list',
  '全部删除': 'Delete all',
  '全部展开': 'Expand all',
  '创建': 'Create',
  '删除定时任务': 'Delete scheduled task',
  '删除账号失败，请重试': 'Failed to delete the account. Try again',
  '刷新': 'Refresh',
  '压缩': 'Compact',
  '发送': 'Send',
  '取消等待': 'Cancel queue wait',
  '在电脑 ZCodeProject 下创建并进入': 'Create it under the desktop ZCodeProject and open it',
  '复制会话 ID': 'Copy session ID',
  '子智能体会话为只读，模式跟随主会话': 'Sub-agent sessions are read-only; the mode follows the main session',
  '子智能体定义文件将被删除，不可恢复。': 'The subagent definition file will be deleted. This cannot be undone.',
  '将核销一次重置机会，把 5 小时窗口额度恢复满额。': 'This uses one reset credit to restore the 5-hour quota in full.',
  '工作区切换未完成，请稍后从项目列表打开': 'Workspace switch unfinished — open it later from the project list',
  '已切换提供商——API key 不通用，请更新为新平台的 key': 'Provider switched — API keys do not carry over. Update the key for the new platform',
  '已删除': 'Deleted',
  '已归档的任务': 'Archived tasks',
  '已禁用': 'Disabled',
  '已获取凭据，但保存到本机连续失败。请重试；反复失败请反馈问题。': 'Credentials received, but saving to this device keeps failing. Try again; if it keeps failing, please report the issue.',
  '已重置，额度刷新中': 'Reset done. Refreshing quota',
  '当前没有后台工作': 'No background tasks right now',
  '找不到该任务所属的工作区，可能已被桌面端移除': 'Workspace for this task not found — it may have been removed on the desktop',
  '文件选择器不可用': 'File picker unavailable',
  '最近': 'Recent',
  '有一条发送失败的消息已暂存': 'A message that failed to send is saved as a draft',
  '权限': 'Permissions',
  '模型目录暂不可用（会话激活后自动恢复）。': 'Model catalog temporarily unavailable (restores once the session is active).',
  '模式': 'Mode',
  '此工作区暂无技能（桌面端安装后可用）': 'No skills in this workspace yet (install them on the desktop first)',
  '没有输出。': 'No output.',
  '添加': 'Add',
  '知道了': 'Got it',
  '确认': 'Confirm',
  '编辑消息': 'Edit message',
  '计划模式': 'Plan mode',
  '计划模式已随权限切换关闭（重新打开请用计划开关）': 'Plan mode was turned off with the permission switch (re-enable it with the plan toggle)',
  '该任务不在当前工作区，可能已被移除': 'This task is not in the current workspace — it may have been removed',
  '该电脑还在重连，稍后再试': 'This computer is still reconnecting — try again shortly',
  '该目录项缺少供应商信息，无法挂起': 'This catalog entry is missing provider info; it cannot be queued',
  '跳过': 'Skip',
  '重发': 'Resend',
  '重发后，这条消息之后的所有回复将被丢弃并重新生成。': 'After resending, all replies after this message will be discarded and regenerated.',
  '重命名任务': 'Rename task',
  '重新登录': 'Sign in again',
  '重新获取目录': 'Reload catalog',
  '重置额度？': 'Reset quota?',
  '（本文件无文本 hunk）': '(no text hunks in this file)',

  '跟随系统': 'System',
  '设置': 'Settings',
  '外观': 'Appearance',
  '偏好': 'Preferences',
  '功能': 'Features',
  '关于': 'About',
  '开源许可': 'Open-source licenses',
  '图表数据获取失败，额度卡不受影响；下拉可重试': 'Chart data failed to load; quota cards are unaffected. Pull down to retry.',
  '当前未连接电脑，稍后再试': 'Not connected to a computer. Try again later.',
  '未连接，已排队待发送（': 'Offline — queued for sending (',
  // （三路同报）：英文侧补右括号与中文 `）` 对称，否则断网
  // 排队条括号永不闭合。
  ' 条），恢复连接后自动发出': ' message(s). They will be sent automatically when the connection recovers)',
  '展开': 'Expand',
  // 早前批次（官方福利领取）：领取卡文案——
  // '领取失败，请稍后重试。'/'活动已结束或套餐暂不可领取。'
  // 官方词表已有（official_l10n.g），此处只补手机特有。
  '官方福利': 'Official reward',
  '领取您的专属福利': 'Claim your exclusive reward',
  '领取中…': 'Claiming…',
  // 福利卡归属账号行：卡片跟「当前账号」，顶栏显示电脑所绑账号。
  '归属账号：': 'Account: ',
  '账号凭据已失效，请重新登录后再领取。':
      'Account credentials expired. Please sign in again to claim.',
  '领取结果未知，请稍后重试。': 'Claim result unknown. Try again later.',
  // marketing-native-claim-1：手机端原生领取——成功提示、
  // 官方阿里云验证宿主页与降级/重试文案。
  '已领取，可在模型选择中切换使用': 'Claimed. Switch the model to start using it.',
  '安全验证': 'Security verification',
  '正在进行安全验证…': 'Security verification in progress…',
  '安全验证未完成，请重试': 'Security verification was not completed. Try again.',
  '安全验证未完成，请重新验证后再领取。':
      'Security verification was not completed. Verify again before claiming.',
  '重新验证': 'Verify again',
  '安全验证不可用': 'Security verification unavailable',
  '当前设备无法打开网页组件，请返回后重试。':
      'This device cannot open the web component. Go back and try again.',
  // 早前批次：收起条文案（收起/展开已有词表项）。
  '官方福利待领取': 'Reward waiting to be claimed',
  // 窄档短文案（232dp 档全文案只剩「官方福…」）。
  '待领取福利': 'Unclaimed reward',
  '已关闭，本会话内不再提醒': 'Dismissed for this session',
  '用网页版打开（备用通道）': 'Open web version (fallback channel)',
  '网页版远控（备用通道）': 'Web remote control (fallback)',
  '网页组件不可用：': 'Web view unavailable: ',
  '加载异常：': 'Load error: ',
  '模型已覆盖': 'Model overridden',
  '覆盖「': 'Override model & effort for "',
  '」的模型与思考档': '"',
  '插件子智能体是只读档案（升级会被覆写），这里只覆盖模型与思考档，保存到你的用户配置。': 'Plugin subagents are read-only profiles (overwritten on upgrade). Only the model and effort are overridden here, saved to your user settings.',
  '内置子智能体是只读档案，这里只覆盖模型与思考档，保存到你的用户配置。': 'Built-in subagents are read-only profiles. Only the model and effort are overridden here, saved to your user settings.',
  '思考档（默认继承）': 'Effort (default inherit)',
  '清除覆盖': 'Clear override',
  '保存中…': 'Saving…',
  '保存失败：': 'Save failed: ',
  '已保存；下发桌面端失败：': 'Saved; failed to push to desktop: ',
  '提问自动采纳': 'Ask-user auto-resolution',
  '关闭后 AI 提问不再倒计时自动选择（仍可手动作答）': 'When off, AI questions no longer auto-pick when the countdown ends (you can still answer manually)',
  '搜索名称或描述': 'Search name or description',
  '待办 · ': 'Todo · ',
  '自定义答案…': 'Custom answer…',
  '自定义：': 'Custom: ',
  '输入自定义答案': 'Type a custom answer',
  '当前回合不接受新输入': 'This turn is not accepting new input',
  '当前回合不接受新输入（': 'This turn is not accepting new input (',
  '已取消发送': 'Send cancelled',
  '有排队的消息': 'Queued messages pending',
  '回合已结束但队列里有待发消息。清空队列后发送，还是保留队列立即发送？': 'The turn ended but there are queued messages. Send after clearing the queue, or keep the queue and send now?',
  '清空队列后发送': 'Clear queue & send',
  '保留队列发送': 'Keep queue & send',
  '已确认上次发送送达（无需重发），横幅稍后消失': 'Confirmed: your last message was delivered. This banner will disappear shortly.',
  '重新核对': 'Recheck',
  '已确认上次发送未送达，草稿可重发': 'Confirmed: your last message was NOT delivered. You can resend the draft.',
  '从左侧选择任务，或点「新建任务」开始':
      'Select a task on the left, or tap "New task" to start',
  '撤销这条排队消息': 'Cancel this queued message',
  '非官方第三方客户端，与 ZCode/智谱无关联。':
      'Unofficial third-party client. Not affiliated with ZCode or Zhipu.',
  '第三方来源详见仓库 THIRD-PARTY-NOTICES.md。': 'See THIRD-PARTY-NOTICES.md in the repository for third-party attributions.',
  // 关于页（2026-11-04 开源说明聚合批）：声明/隐私/许可入口
  '关于 ZPocket': 'About ZPocket',
  'ZCode 桌面端的非官方安卓客户端': 'Unofficial Android client for ZCode desktop',
  '声明': 'Notices',
  '隐私': 'Privacy',
  '开源': 'Open source',
  '版权': 'Copyright',
  '本项目为社区驱动的第三方客户端，与 ZCode / 智谱无关联、未经其授权或认可；ZCode 名称归其所有者。本应用基于开源项目 zcode-pocket（Apache 2.0）修改。':
      'This is a community-driven third-party client. It is not affiliated with, authorized by, or endorsed by ZCode or Zhipu. The ZCode name belongs to its owner. This app is a modification of the open-source project zcode-pocket (Apache 2.0).',
  '使用本应用连接 ZCode 官方服务时，须自行遵守官方服务条款：现行条款默认限非商业的个人研究学习用途，商业使用需与官方另行约定。':
      'When using this app with the official ZCode service, you must comply with the official terms of service. The current terms are limited to non-commercial personal research and learning by default; commercial use requires a separate agreement with the service provider.',
  '本应用无遥测、无第三方统计；聊天与任务数据只连你配置的 ZCode 桌面端 / 官方服务。凭据保存在系统安全存储，系统云备份已关闭。':
      'This app has no telemetry and no third-party analytics. Chat and task data only connect to the ZCode desktop you configure or the official service. Credentials are stored in secure system storage, and system cloud backup is disabled.',
  '锁屏默认可能显示通知内容：任务标题与最近回复的前 60 字；可在系统设置中隐藏敏感通知或关闭锁屏通知。':
      'The lock screen may show notification content by default: the task title and up to 60 characters of the latest reply. You can hide sensitive notifications or disable lock-screen notifications in system settings.',
  '项目许可证（Apache 2.0）': 'Project license (Apache 2.0)',
  'Apache License 2.0 全文随包分发':
      'Apache License 2.0 full text is bundled with this app',
  '项目许可证': 'Project license',
  '第三方来源声明': 'Third-party notices',
  '移植来源、品牌图标与商标说明': 'Porting sources, brand icons and trademark notices',
  '开源依赖许可': 'Open-source dependency licenses',
  '随安装包分发的第三方依赖许可文本':
      'License texts of third-party dependencies distributed with this app',
  '读取失败': 'Failed to load',
  '切换电脑失败，请重试': 'Failed to switch computer. Please try again.',
  '对话': 'Conversation',
  '通知': 'Notifications',
  '语音输入': 'Voice input',
  '账号管理': 'Account management',
  '子智能体': 'Subagents',
  '订阅用量': 'Subscription usage',
  '项目': 'Project',
  '项目排序': 'Project order',
  '连接失败': 'Failed',
  '删除': 'Delete',
  '重命名': 'Rename',
  '分支': 'Branch',
  '重试': 'Retry',
  '已完成': 'Completed',
  '定时任务': 'Scheduled tasks',
  // 早前批次：宽屏顶栏左栏收起/展开钮 tooltip。

  // 应用内更新（in-app-update-1）。
  '软件更新': 'Software update',
  '检查新版本并应用内下载安装（需安装权限）':
      'Check for updates and download in-app (install permission required)',
  '应用内更新': 'In-app updates',
  '关闭后仅提示新版本，不下载也不申请安装权限': 'When off, only notify about new versions; no downloads and no install permission request',
  '检查更新失败，请稍后再试': 'Update check failed. Try again later',
  '已是最新版本': 'You are on the latest version',
  '内部分发构建已禁用在线更新': 'In-app update check is disabled for this internal build',
  '发现新版本': 'New version available',
  '稍后': 'Later',
  '立即更新': 'Update now',
  '使用移动数据下载？': 'Download over mobile data?',
  '安装包约 31MB，当前在移动网络下':
      'The update is about 31MB and you are on a mobile network',
  '继续下载': 'Download',
  '请在系统设置中允许本应用安装应用，然后回来重新点「立即更新」': 'Please allow this app to install apps in system settings, then tap Update now again',
  '当前为自行构建版本，无法应用内更新到官方包（签名不同），请手动下载安装': 'This is a self-built build; in-app update to the official package is not possible (different signature). Please download manually',
  '未找到适配本机架构的安装包': 'No package found for this device architecture',
  '下载失败，请稍后重试（重试会从断点继续）':
      'Download failed. Try again later (retry resumes from where it stopped)',
  '安装包校验失败（可能被篡改或下载不完整），已删除，请重试': 'Package verification failed (possibly tampered or incomplete). File deleted; please retry',
  '无法调起安装器，请到 GitHub Releases 手动下载': 'Could not launch the installer. Please download manually from GitHub Releases',
  '正在下载更新': 'Downloading update',
  '准备中…': 'Preparing…',
  '下载失败': 'Download failed',
  // dup-skipped '重试': 'Retry',
  // dup-skipped '取消': 'Cancel',
  // dup-skipped '关闭': 'Close',
  '应用内更新已关闭，请到 GitHub Releases 手动下载':
      'In-app updates are off. Please download manually from GitHub Releases',
  // 产物分享（早前批次）：产物行/预览页入口+进度弹窗。
  '分享': 'Share',
  '正在获取产物…': 'Fetching artifact…',
  '产物过大（超过 150MB），无法分享': 'Artifact too large (over 150 MB) to share',
  '下载产物失败：': 'Failed to fetch artifact: ',
  '分享失败': 'Share failed',
  'PIN 码': 'PIN',
  '应用锁数据缺失，已停用；请到设置中重新开启':
      'App lock data missing; lock disabled. Re-enable it in Settings',
  '设备未设置系统屏幕锁，无法验证；请先在系统设置中配置锁屏': 'No system screen lock is set, verification unavailable. Configure a screen lock in system settings first',
  '打开系统安全设置': 'Open system security settings',
  '任务列表已收起': 'Task list collapsed',
  // 应用锁（app-lock-1）：设置页+锁屏。
  '应用锁': 'App lock',
  '冷启动与后台锁定需验证（系统锁屏 / PIN 码）':
      'Verify on cold start and after backgrounding (system lock / PIN)',
  '应用已锁定': 'App locked',
  '解锁': 'Unlock',
  '验证中…': 'Verifying…',
  '输入 PIN 码': 'Enter PIN',
  'PIN 码不正确': 'Incorrect PIN',
  '尝试次数过多，请稍后再试': 'Too many attempts. Try again later',
  '解锁方式': 'Unlock method',
  '不使用应用锁': 'No app lock',
  '系统锁屏': 'System screen lock',
  '指纹 / 面容 / 图案 / PIN（跟随系统锁设置）':
      'Fingerprint / face / pattern / PIN (follows system lock settings)',
  '应用内独立 PIN 码': 'Separate in-app PIN',
  '开启后每次冷启动需验证；切换或关闭应用锁需先通过当前方式验证。': 'Verify on every cold start; changing or disabling the app lock requires the current method first.',
  '自动锁定': 'Auto lock',
  '立即': 'Immediately',
  '30 秒': '30 s',
  '1 分钟': '1 min',
  '5 分钟': '5 min',
  '冷启动始终需要验证；此处控制切后台多久后需要重新验证。': 'Cold start always requires verification; this controls how long in the background triggers re-verification.',
  '锁定时防截屏与缩略图': 'Block screenshots and thumbnails while locked',
  '仅锁定界面期间生效；解锁后可正常截屏': 'Only while the lock screen is shown; screenshots work normally after unlock',
  '修改 PIN 码': 'Change PIN',
  '设置 PIN 码': 'Set PIN',
  '设置新 PIN 码': 'Set new PIN',
  '再次输入确认': 'Re-enter to confirm',
  '输入当前 PIN 码以继续': 'Enter current PIN to continue',
  '4-6 位数字': '4-6 digits',
  '两次输入不一致': 'Entries do not match',
  'PIN 需为 4-6 位数字': 'PIN must be 4-6 digits',
  '验证未通过，保持原设置': 'Verification failed; keeping current setting',
  '验证未通过': 'Verification failed',
  '此设备未设置系统屏幕锁，请先在系统设置中配置锁屏': 'No system screen lock is set. Configure a screen lock in system settings first',
  'PIN 码已更新': 'PIN updated',
  '确定': 'OK',
  '收起任务列表': 'Collapse task list',
  '展开任务列表': 'Expand task list',
  '主题': 'Theme',
  '关闭': 'Close',
  '个人套餐': 'Individual Plan',
  '简体中文': 'Simplified Chinese',
  '语言': 'Language',
  '跟随系统或选择简体中文/English': 'Follow system or choose Chinese/English',
  '回到本回合开始': 'Back to start of this turn',
  '收起本回合输出': 'Collapse this turn’s output',
  '展开本回合输出': 'Expand this turn’s output',
  '没有找到本回合开始': 'Could not find the start of this turn',
  '加载更早消息': 'Load earlier messages',
  '正在思考…': 'Thinking…',
  '正在恢复工作区': 'Restoring workspace',
  // 首页缓存条只说「上次的内容」；结论由顶部状态横幅说一次。
  '显示上次同步内容': 'Showing last synced content',
  '等待桌面端确认…': 'Waiting for desktop confirmation…',
  '保存到手机': 'Save to phone',
  '保存附件到手机': 'Save attachment to phone',
  '已保存到手机': 'Saved to phone',
  '已保存到手机：': 'Saved to phone: ',
  '保存失败，请重试': 'Save failed. Try again',
  '文件为空，无法保存': 'File is empty; nothing to save',
  '正在获取文件…': 'Fetching file…',
  '工作区中未找到该文件': 'File not found in the workspace',
  '复制路径': 'Copy path',
  '路径已复制': 'Path copied',
  '预览': 'Preview',
  '二进制文件，仅支持保存后用系统应用打开': 'Binary file — save it and open with another app',
  '文件较大，仅预览前 256KB；保存后可查看全文': 'Large file — showing the first 256KB only. Save to view the full text',
  '电脑端已切换到账号「': 'Desktop switched to “',
  '这台电脑有多个在线连接': 'Multiple desktop connections',
  '电脑端 ZCode 不在线，或换了账号':
      'Desktop ZCode is offline or on another account',
  '选择连接': 'Choose connection',
  '暂时查不到这台电脑的状态，请稍后再试':
      'Could not check this computer right now. Try again later.',
  // 账号↔电脑连线图（account-wiring-1）
  '账号与电脑': 'Accounts & computers',
  '电脑': 'Computers',
  '「': '“',
  '该账号的登录凭据不存在或已过期（可能刚被删除）。到「设置 · 账号与电脑」重新登录该账号后，电脑会自动接回': 'The account credentials are missing or expired (it may have just been removed). Open Settings → Accounts & computers and sign in again; the computer reconnects automatically.',
  '」在线': '” online',
  '可连接': 'Ready to connect',
  '电脑端不在线': 'Desktop offline',
  '等待电脑': 'Waiting for desktop',
  '多个在线连接': 'Multiple connections',
  '身份已更新': 'Identity updated',
  '连接这台电脑': 'Connect this computer',
  '重新连接这台电脑': 'Reconnect this computer',
  '改绑到「': 'Rebind to “',
  '」并连接': '” and connect',
  '接上新身份并连接': 'Connect to the new identity',
  '移除电脑': 'Remove computer',
  '重新检查电脑状态': 'Check computer status again',
  '未绑定账号': 'Unbound',
  '重新登录后可连接': 'Sign in again',
  '建议重新添加电脑': 'Re-add computer',
  '重命名失败：': 'Rename failed: ',
  '还没有账号。添加账号后，这里会显示每个账号连着哪些电脑。':
      'No accounts yet. Once you add one, this view shows which computers each account connects to.',
  '部分账号的设备清单没取到，在线状态可能不准':
      'Some device lists could not be loaded; online status may be inaccurate',
  // 连线图可读性优化（account-wiring-2）
  '台电脑': 'computers',
  '连线状态': 'Connection lines',
  '已连接': 'Connected',
  '不在线': 'Offline',
  '不在线／未连接': 'Offline / Not connected',
  '换账号（点按改绑）': 'Account changed (tap to rebind)',
  '连线说明': 'Connection guide',
  '收起连线说明': 'Hide connection guide',
  '点账号管理账号，点电脑管理连接。':
      'Tap an account to manage it, or a computer to manage its connection.',
  '点账号管理账号，点电脑管理连接。「当前账号」用于新扫码配对与设备列表。':
      'Tap an account to manage it, or a computer to manage its connection. The current account is used for new pairing and the device list.',
  '点账号可设为当前、添加电脑、重命名或删除；点电脑可连接或改绑。电脑端换了账号时连线变成虚线，点那台电脑即可改绑。「当前账号」用于新扫码配对与设备列表。':
      'Tap an account to set it as current, add a computer, rename or delete it; tap a computer to connect or rebind. When the desktop switches account, its line turns dashed — tap that computer to rebind. The current account is used for new pairing and the device list.',
  '连接已恢复，正在重新打开工作区…': 'Connection restored. Reopening workspace…',
  '网络波动': 'Network fluctuation',
  '(未命名任务)': 'Untitled task',
  '任务主页': 'Task home',
  '新建': 'New',
  '运行中': 'Running',
  '运行中…': 'Running…',
  '工作中': 'Working',
  '执行中': 'Running',
  '待处理': 'Pending',
  '空闲': 'Idle',
  '完成': 'Done',
  '模型': 'Model',
  '模型用量': 'Model usage',
  '正在载入对话历史…': 'Loading conversation history…',
  '首次打开需要唤醒会话，可能要等一会': 'The first open may take a moment to wake the session',
  '新会话': 'New session',
  '正在获取可切换目录…': 'Loading available options…',
  '思考强度': 'Thinking level',
  '选择将随下一条消息发送时生效（桌面同款语义）': 'Your selection applies with the next message',
  '清除挂起': 'Clear pending',
  '工具请求权限 · Bash': 'Tool permission request · Bash',
  '允许一次': 'Allow once',
  '等待你的选择': 'Waiting for your selection',
  '选择后继续': 'Continue with selection',
  '当前': 'Current',
  '连接中…': 'Connecting…',
  '少': 'Less',
  '多': 'More',
  '中文': 'Chinese',
  '扫码添加电脑': 'Scan to add computer',
  '跟随系统或固定浅色/深色': 'Follow system or use light/dark',
  '工具活动的显示与运行中新消息的处理方式': 'Tool activity and new-message handling during runs',
  '审批、任务完成等事件的提醒开关与通知台账':
      'Approval and task notifications, plus notification history',
  '听写内容自动整理成规范指令': 'Turn dictated speech into clear instructions',
  '多账号添加/切换/删除（电脑按账号归属连接）':
      'Add, switch, or remove accounts and their computers',
  '定义/启停/编辑（与桌面端设置同步）':
      'Define, enable, and edit subagents in sync with desktop settings',
  '额度/配额/订阅详情': 'Quota, limits, and subscription details',
  '收起': 'Collapse',
  '刚刚': 'Just now',
  '昨天': 'Yesterday',
  // 早前批次：桌面真实入口=左侧边栏底部「移动端远程控制」（官方
  // UI i18n webRemoteControl.trigger 实证；旧「设置→远程控制→手机连接」
  // 路径不存在，用户照做找不到二维码）。
  '在电脑上打开 ZCode，点击左侧边栏底部的「移动端远程控制」显示二维码；用本机扫码，或复制链接粘贴到下方。链接即凭据，请勿转发他人。': 'On your computer, open ZCode and click “Mobile remote control” at the bottom of the left sidebar to show the QR code. Scan it with this device, or paste the link below. The link is a credential—do not share it.',
  '照片': 'Photos',
  '相册不可用': 'Photo library unavailable',
  '对准桌面端「移动端远程控制」弹窗显示的二维码': 'Point the camera at the QR code in the “Mobile remote control” panel on your desktop',
  // 扫码无预览模式新文案（qr_scan_page）。
  '对准桌面端「移动端远程控制」弹窗显示的二维码（无取景预览：对准框内即可识别）': 'Point the camera at the QR code in the "Mobile remote control" panel on your desktop (no live preview: align within the frame)',
  '画面异常？切换无预览模式': 'Black screen? Switch to no-preview',
  '开启相机实时预览': 'Enable live camera preview',
  '相机不可用，请返回改用「粘贴链接」添加':
      'Camera unavailable. Please go back and use Paste link instead',
  '思考强度 ': 'Thinking level ',
  '总结这个项目': 'Summarize this project',
  '或粘贴链接': 'Or paste a link',
  '扫码添加': 'Scan to add',
  '换账号重连': 'Switch account and reconnect',
  '添加电脑': 'Add computer',
  '电脑端 ZCode 登录的账号和当前用于连接的账号不一致。点下方「换账号重连」登录电脑端所用账号后自动重试': 'The account signed in to ZCode on this computer differs from the account used for this connection. Tap “Switch account and reconnect” below to sign in with the computer’s account and try again',
  '解释最近改动': 'Explain recent changes',
  '账号登录（新版桌面 3.16+）': 'Sign in with your account (desktop 3.16+)',
  '跑一下测试': 'Run tests',
  '运行命令 · npm test --integration': 'Run command · npm test --integration',
  '这台电脑属于另一个账号': 'This computer belongs to another account',
  '连接': 'Connect',
  '  M3 expressive 参数，跟手更强': '  M3 expressive tuning, more responsive',
  '  当前缓动曲线版，稳定后再升级': '  Current easing version; upgrade after it stabilizes',
  '先看这版再说': 'Review this version first',
  '动效': 'Motion',
  '动效质感这版先看，还是直接上弹簧物理升级？':
      'Review this motion style first, or upgrade to spring physics now?',
  '添加账号（官方登录）': 'Add account (official sign-in)',
  '直接上弹簧': 'Use spring physics',
  '账号': 'Accounts',
  '未知账号': 'Unknown account',
  '设为当前': 'Set current',
  '删除账号': 'Delete account',
  '任务完成': 'Task completed',
  '任务失败': 'Task failed',
  '等你输入': 'Waiting for your input',
  '等你审批': 'Approval required',
  '目标达成': 'Goal achieved',
  '目标验证失败': 'Goal verification failed',
  '目标未达成': 'Goal not achieved',
  '目标验证中': 'Verifying goal',
  '点按查看任务列表': 'Tap to view tasks',
  '点按查看任务': 'Tap to view task',
  '审批提醒': 'Approval reminders',
  '目标进展': 'Goal progress',
  '显示工具调用': 'Show tool calls',
  '关闭后隐藏 edit / bash / read / write 等工具活动，仅保留思考与回复内容': 'When off, hide edit / bash / read / write tool activity and keep only reasoning and replies',
  '代码语法高亮': 'Code syntax highlighting',
  '回复中代码块的关键字/字符串等着色（对齐官方桌面端，浅深两套自动跟随；关闭后恢复纯文本）': 'Color keywords, strings, and more in code blocks, matching desktop light and dark themes; turn off for plain text',
  '运行中收到新消息': 'New messages during a run',
  '队列：排队等当前回合结束后依次发送':
      'Queue: send messages in order after the current turn ends',
  '开启后后台保持连接，任务完成/失败/等审批实时通知（首次开启建议先过一遍下方「后台保障设置」）；关闭时退到后台约一分半钟自动断开省电，回前台数秒恢复': 'When on, stay connected in the background for completion, failure, and approval notifications. Review “Background reliability settings” before first use. When off, disconnect after about 90 seconds in the background to save power and reconnect within seconds of returning.',
  // iOS 档（早前批次）：无保活，前台实时+回前台对账。
  '开启后使用期间实时通知任务完成/失败/等待审批；iOS 后台不保持连接，回到 App 时自动补齐错过的事件并通知': 'When on, get real-time notifications for completions, failures, and approvals while using the app. iOS does not stay connected in the background; missed events are caught up and notified when you return.',
  '等审批通知': 'Approval notifications',
  '会话等待你审批或输入时提醒': 'Notify when a session needs approval or input',
  '任务完成通知': 'Task completion notifications',
  '任务完成/失败时提醒（含离线期间的完成汇总）':
      'Notify on task completion or failure, including offline summaries',
  // 任务完成横幅（orientation-unlock-1）：Android 渠道高优档开关。
  '任务完成横幅': 'Task completion banners',
  '开启后任务完成以顶部横幅弹出（更醒目），关闭则仅状态栏与锁屏提醒':
      'Show task completions as heads-up banners at the top of the screen; when off, they appear only in the status bar and on the lock screen',
  '任务完成（横幅）': 'Task completed (banner)',
  '目标进展通知': 'Goal progress notifications',
  '目标模式达成/未达成结论时提醒': 'Notify when a goal is achieved or not achieved',
  '后台保障设置': 'Background reliability settings',
  '部分手机的省电白名单（开"审批提醒"前配一次）': 'Battery optimization whitelist on some devices (set up once before enabling approval reminders)',
  '通知台账': 'Notification history',
  '逐条核对"零漏发"（事件/处置结果/点开记录）':
      'Review every event, action, and tap to confirm nothing was missed',
  '口语自动整理': 'Automatic speech cleanup',
  '听写直接进输入框（填 API key 后可把口语整理成规范指令）': 'Dictate directly into the composer; add an API key to turn speech into clear instructions',
  '整理服务提供商': 'Cleanup provider',
  '智谱（免费档模型）': 'Zhipu (free model)',
  '智谱 API key（整理用）': 'Zhipu API key (for cleanup)',
  '未设置——整理步骤将跳过': 'Not set—cleanup will be skipped',
  '正在获取额度（需访问账号服务，网络不佳时较慢）': 'Fetching quota (requires the account service and may be slow on poor connections)',
  '未连接电脑': 'No computer connected',
  '刷新工作区列表': 'Refresh workspace list',
  '没有归档任务': 'No archived tasks',
  '已归档任务': 'Archived tasks',
  '复制全部': 'Copy all',
  '还没有通知事件\n连接电脑并产生任务活动后，这里会逐条记录': 'No notification events yet\nConnect a computer and task activity will be recorded here',
  '未连接工作区': 'No workspace connected',
  '加载失败：未打开工作区': 'Failed to load: no workspace is open',
  '关闭额度提醒': 'Dismiss quota reminder',
  '本额度周期内不再提示': 'No more reminders this quota period',
  '已置顶': 'Pinned',
  '已取消置顶': 'Unpinned',
  '已归档': 'Archived',
  '可撤销的置顶与归档、额度提示不再提醒、待办进度': 'Undo for pin and archive, quieter quota reminders, todo progress',
  '置顶与归档可撤销': 'Undo pin and archive',
  '任务主页长按菜单和会话菜单里的置顶、取消置顶、归档，成功后都可以在提示条上点「撤销」撤回，误操作不用再去翻列表。': 'Pin, unpin and archive from the task home long-press menu or the conversation menu can all be undone from the confirmation message, so a slip no longer means hunting through the list.',
  '额度提示可「不再提示」': 'Quota reminders can be turned off',
  '个人套餐的额度不足提示条关闭后，本额度周期内不再出现；换了周期、换了账号或额度状态升级时会重新提醒，提示条上可随时撤销。': 'Once you dismiss the low-quota banner on a personal plan, it stays hidden for the current quota period. It comes back in a new period, for another account, or when the quota state gets worse, and you can undo right from the message.',
  '待办完成进度': 'To-do completion progress',
  '「计划清单」和时间线里的待办卡新增完成进度条与完成计数，清单开着时随任务推进实时更新。': 'The plan checklist and the to-do cards in the timeline now show a progress bar and a completed count, updating live while the checklist is open.',
  '附件类型识别更准确': 'More accurate attachment types',
  '上传代码、配置文件和 Office 文档时，类型声明与官方一致，桌面端能准确识别；任意二进制文件照常可以上传。': 'Code, config and Office files now declare the same types as the official client, so the desktop recognizes them correctly. Any binary file can still be uploaded.',
  '系统分享接收、工作区图片直读预览、脱敏诊断日志导出': 'System share intake, workspace image preview, redacted diagnostic logs',
  '系统分享直接发给 ZPocket': 'Share straight into ZPocket',
  '在相册、浏览器或文件管理器里点击系统「分享 → ZPocket」，可将文本、链接或最多 10 个文件（单文件 ≤20MB）直接填入目标会话或新建任务，不会自动发送，锁定态下需先解锁。': 'Use Android Share → ZPocket from gallery, browser or file manager to send text, links or up to 10 files (≤20MB each) into an existing or new task without auto-sending. App lock is respected before intake.',
  '工作区图片应用内直读预览': 'In-app workspace image preview',
  '聊天路径点按、文件摘要卡与工作区文件浏览器中的 PNG/JPG/WebP/GIF/BMP 图片（≤16MB）支持按需直读并在应用内双指缩放预览，顶栏可直接保存到手机或分享；超限自动降级流式保存。': 'Tap PNG, JPG, WebP, GIF or BMP images (≤16MB) from chat paths, file summary cards or the workspace browser to pinch-zoom in-app, save or share. Larger images fall back to streaming save.',
  '脱敏诊断日志一键导出': 'One-tap redacted diagnostic logs',
  '在「设置 → 关于」新增「导出诊断日志」，仅导出本次运行内存中的最近日志并自动剥离令牌、密钥、路径用户名、邮箱与设备 ID，零遥测、不落盘常驻，方便排障反馈。': 'Export recent in-memory logs from Settings → About with tokens, keys, usernames in paths, emails and device IDs automatically redacted. Zero telemetry and no persistent log files.',
  '稳定性加固：通知栏审批修复、系统分享后台拷贝与防回归防线': 'Stability hardening: notification approvals fix, background share copy, and regression guards',
  '通知栏审批快捷动作修复': 'Notification approval quick actions fixed',
  '修复通知栏审批条目状态判定失真导致快捷批准、拒绝与带批注回复轮询未启动的问题，现在审批通知入栏后即可即时响应。': 'Fixed active-approval detection that prevented notification approve, decline and quick-reply actions from polling, restoring instant response when approval notifications arrive.',
  '系统分享移至后台线程防卡顿': 'Background copy for system share intake',
  '将 Android 系统分享的大文件拷贝与过期缓存清理移出 UI 主线程，避免从相册、网盘或聊天软件分享多文件时卡顿，并自动清理热启动覆盖产生的残留临时文件。': 'Moved Android system-share file copying and stale cache cleanup off the UI thread to prevent jank when sharing large files, and automatically cleans up superseded temporary files.',
  '多页面异步安全与配置加载防错位': 'Async UI safety & key-mapped preferences',
  '补齐更新弹窗、文件回滚与队列编辑等 20 处跨异步上下文守卫；重构偏好存储为按键映射读取并统一诊断日志输出，显著降低长期迭代引入回归的风险。': 'Guarded 20 async BuildContext sites across update, rollback and queue flows, refactored preference loading to key-based lookup, and unified diagnostic logging to prevent long-term regressions.',
  '套餐额度剩余 8%（低额度提醒）': '8% of plan quota remaining (low quota warning)',
  '收起候选面板': 'Hide suggestions',
  '命令 · 能力': 'Command · Capability',
  '读取文件': 'Read file',
  '正在加载任务…': 'Loading tasks…',
  // 优化批 #2/#3：加载态与异常人话映射文案。
  '正在加载设备…': 'Loading devices…',
  '正在加载子代理…': 'Loading subagents…',
  '正在加载自动化…': 'Loading automations…',
  '网络不佳，请稍后再试': 'Slow network. Please try again later.',
  '账号凭据失效，请重新登录': 'Your sign-in has expired. Please sign in again.',
  '加载失败，请重试': 'Failed to load. Please try again.',
  // 优化批 #3 连带：错误行直显 _error（原「加载失败：未打开工作区」
  // 拼接形态拆开），单独注册两条组成文案。
  '未打开工作区': 'No workspace is open',
  '文件变更': 'File changes',
  '上下文': 'Context',
  '活跃中': 'Active',
  '活动历史': 'Activity history',
  '活动详情': 'Activity details',
  '计划清单': 'Plan items',
  '当前没有计划': 'No active plan',
  '待办': 'Pending',
  '未达成': 'Not satisfied',
  '子智能体目录': 'Subagent directory',
  '工作流目录': 'Workflow directory',
  '工作流任务': 'Workflow task',
  '当前模式：': 'Mode: ',
  ' · 计划已开启': ' · Plan on',
  ' · 点按切换': ' · Tap to change',
  '本回合没有文件变更': 'No file changes in this turn',
  '后台与通知保障': 'Background and notification reliability',
  '部分手机的省电机制会在后台清理应用——代码全部正确，通知仍可能收不到。开启「审批提醒」前，请把下面几步一次配好（全程只需配置一次）。': 'Battery management on some devices can kill background apps. Even if the code is correct, notifications may still be missed. Before enabling approval reminders, complete these steps once.',
  '启动管理三开关': 'Three background launch switches',
  '设置 → 应用 → 应用启动管理 → ZPocket → 改为"手动管理"，开启 自启动 / 关联启动 / 后台活动 三个开关。': 'Settings → Apps → App launch → ZPocket → choose Manual management, then enable Auto-launch, Secondary launch, and Background activity.',
  // 引导页第 1 步按厂商档位出文案（华为档零变化，
  // 其余为新增档；华为/荣耀两条 footnote 与「跳转失败」是存量串本批
  // 补译——此前英文界面点跳转按钮会冒中文）。
  '设置 → 应用 → 应用启动管理 → ZPocket → 改为"手动管理"，开启 自启动 / 关联启动 / 后台活动 三个开关（老系统在 手机管家 内）。':
      'Settings → Apps → App launch → ZPocket → choose Manual management, then enable Auto-launch, Secondary launch, and Background activity (on older systems this lives in Phone Manager).',
  '自启动与后台运行': 'Auto-launch and background activity',
  '自启动与省电策略': 'Auto-launch and battery strategy',
  '设置 → 应用 → 应用管理 → ZPocket → 开启「自启动」；再到 设置 → 电池 → 后台耗电管理，允许 ZPocket 后台运行（OriginOS 的后台清理不在应用详情页，须从电池侧放行）。':
      'Settings → Apps → App management → ZPocket → enable Auto-launch; then Settings → Battery → Background power management, allow ZPocket to run in the background (OriginOS background cleanup is not in the app details page — it must be allowed from the battery side).',
  '设置 → 应用设置 → 应用管理 → ZPocket → 开启「自启动」；省电策略 选「无限制」（MIUI 的后台白名单在省电策略里）。':
      'Settings → Manage apps → ZPocket → enable Auto-launch; set Battery saver policy to No restrictions (MIUI\u2019s background allowlist lives in the battery strategy).',
  '设置 → 应用 → 应用管理 → ZPocket → 允许自启动、允许后台运行（部分版本在「耗电管理」内）；再到 设置 → 电池 → 应用速冻，将 ZPocket 移出速冻名单。':
      'Settings → Apps → App management → ZPocket → allow Auto-launch and Background activity (under Power usage on some versions); then Settings → Battery → App quick freeze, remove ZPocket from the frozen list.',
  '请在系统设置中找到 ZPocket 的应用信息页，开启 自启动 / 后台运行 相关开关（不同品牌的入口名称与路径不同，通常在应用详情或电池/省电设置内）。':
      'Open ZPocket\u2019s app info page in system settings and enable the auto-launch / background activity switches (names and locations vary by brand — usually under app details or battery settings).',
  '已跳到「启动管理」：找到 ZPocket 改为手动管理，开启自启动/关联启动/后台活动三个开关':
      'Opened Launch management: set ZPocket to Manual management and enable auto-launch, secondary launch, and background activity',
  '已跳到应用详情页：请点「启动管理」（或「应用启动管理」）进入后改为手动管理，开三个开关':
      'Opened the app details page: tap Launch management (or App launch), switch to Manual management, and enable the three switches',
  '已跳到后台管理页：开启 ZPocket 的自启动与后台运行':
      'Opened the background management page: enable auto-launch and background activity for ZPocket',
  '已跳到自启动管理页：开启 ZPocket 的自启动，省电策略选无限制':
      'Opened the auto-launch management page: enable auto-launch for ZPocket and set the battery strategy to No restrictions',
  '已跳到自启动管理页：允许 ZPocket 自启动与后台运行':
      'Opened the auto-launch management page: allow auto-launch and background activity for ZPocket',
  '已跳到应用详情页：请开启「自启动」；再到 设置 → 电池 → 后台耗电管理 允许后台运行':
      'Opened the app details page: enable Auto-launch there, then go to Settings → Battery → Background power management and allow background activity',
  '已跳到应用详情页：请开启「自启动」；省电策略选「无限制」':
      'Opened the app details page: enable Auto-launch and set the battery strategy to No restrictions',
  '已跳到应用详情页：请允许「自启动/后台运行」；电池 → 应用速冻 移出本应用':
      'Opened the app details page: allow Auto-launch/Background activity there; Battery → App quick freeze, remove this app',
  '已跳到应用详情页：请在应用信息内找到 自启动/后台运行 开关开启':
      'Opened the app details page: find and enable the auto-launch / background activity switches there',
  '跳转失败，请按下方图文步骤手动操作':
      'Could not open automatically. Follow the steps below manually',
  '去设置': 'Open settings',
  '通知双开关': 'Two notification switches',
  '设置 → 通知 → ZPocket：「允许通知」与「锁屏通知」都打开（锁屏上要看到提醒，两个都必须开）。': 'Settings → Notifications → ZPocket: enable both Allow notifications and Lock screen notifications. Both are required to see alerts on the lock screen.',
  '去通知设置': 'Open notification settings',
  '忽略电池优化': 'Ignore battery optimizations',
  '已忽略电池优化': 'Battery optimizations ignored',
  '允许应用不受电池优化限制，后台连接不被系统休眠打断。': 'Allow the app to ignore battery optimizations so background connections are not interrupted by system sleep.',
  '最近任务锁定（手动）': 'Lock the app in Recents (manual)',
  '打开最近任务（多任务）视图 → 找到 ZPocket 卡片 → 下拉（或长按）→ 点锁图标 🔒。锁定后上滑清理不会误清本应用。\n此步无法自动跳转，请在最近任务界面对照操作。': 'Open Recents → find the ZPocket card → swipe down (or long-press) → tap the lock icon 🔒. This prevents the app from being removed when you clear recent apps.\nThis step cannot be opened automatically. Follow it in the Recents screen.',
  '配置完成后回到设置页打开「审批提醒」即可。平时不开提醒时，应用退到后台约一分半钟会主动断开连接以省电，回到前台数秒内自动恢复。': 'After setup, return to Settings and enable Approval reminders. When reminders are off, the app disconnects after about 90 seconds in the background to save power and reconnects within seconds of returning to the foreground.',
  '正在启动语音…': 'Starting voice input…',
  '（开口说话，文字会实时出现在这里）':
      '(Start speaking; recognized text will appear here in real time)',
  '目标': 'Goal',
  '每日': 'Daily',
  '每周': 'Weekly',
  '累计': 'Cumulative',
  '本周': 'This week',
  '累计（截至本周）': 'Cumulative (through this week)',
  '后台工作': 'Background work',
  '已完成待投递': 'Done, awaiting delivery',
  '排队': 'Queued',
  '条': 'entries',
  '暂存消息': 'Unsent draft',
  '结果未知': 'Unknown result',
  '已确认送达': 'Delivered',
  '取消失败': 'Cancel failed',
  '工作区 Hook 审核': 'Workspace hook review',
  '项待信任': 'items pending trust',
  '信任所选（': 'Trust selected (',
  '暂不': 'Not now',
  '源文件': 'Source files',
  '钩子清单（勾选后统一信任）': 'Hooks (select then trust)',
  '这些钩子将在本工作区自动执行命令——确认来源后才应信任': 'These hooks run commands automatically in this workspace — verify the source before trusting',
  '已信任': 'Trusted',
  '待信任': 'Pending trust',
  '已阻止': 'Blocked',
  '策略阻止': 'Blocked by policy',
  '已撤销': 'Revoked',
  '摘要过期': 'Stale digest',
  '不适用': 'Not applicable',
  '信任失败：': 'Trust failed: ',
  '信任未生效（': 'Trust not applied (',
  '审核已更新，请返回重进': 'review updated, please reopen',
  '新建项目': 'New project',
  '名字不能为空': 'Name cannot be empty',
  '已创建项目': 'Project created: ',
  '正在进入…': 'entering…',
  '创建失败：': 'Create failed: ',
  '进入新项目失败：': 'Failed to enter new project: ',
  '该电脑版本不支持在手机上新建项目（请升级桌面端）': 'This desktop version does not support creating projects from mobile (please upgrade)',
  '该看板还没有数据': 'No data in this dashboard yet',
  '无法渲染该看板（规格缺失或不完整）': 'Cannot render this dashboard (missing or invalid spec)',
  '取消失败：': 'Cancel failed: ',
  '点击格子查看当周明细': 'Tap a cell for weekly detail',
  '本会话还没有子智能体': 'No subagents in this session yet',
  '主智能体创建子智能体后，可在这里查看运行状态和结果': 'When the main agent creates subagents, you can review their status and results here',
  '选择电脑': 'Select computer',
  '我的电脑': 'My computers',
  '还没有电脑。扫码添加第一台。': 'No computers yet. Scan to add your first computer.',
  '账号登录': 'Account sign-in',
  '请选择与电脑端相同的登录平台，并使用同一账号':
      'Choose the same sign-in provider and account as on your computer',
  '暂无任务记录': 'No task history',
  '未命名电脑': 'Unnamed computer',
  '未命名任务': 'Untitled task',
  '没有定时任务\n在电脑端 ZCode 设置里创建':
      'No scheduled tasks\nCreate one in ZCode settings on your computer',
  '没有子智能体\n点右下角「新建」创建':
      'No subagents yet\nTap New at the bottom right to create one',
  '插件': 'Plugin',
  // workflow-runs-1（2026-10-30）：工作流 run 页 + 闲时任务卡
  '工作流运行': 'Workflow runs',
  // 早前批次（2026-11-13）：收集产物弹层与顶栏入口。
  '收集产物': 'Collect artifacts',
  // 对抗审查修复批（2026-11-14）：分享/下载/枢纽反馈。
  '产物内容不完整，已丢弃': 'Artifact content incomplete; discarded',
  '未能发送（会话正忙或发送失败），请稍后再试':
      'Could not send (conversation busy or send failed); try again shortly',
  '内容过大，仅加载了部分': 'Content too large; only part was loaded',
  // 早前批次（2026-11-14）：产物下载页。
  '产物下载': 'Downloads',
  '如何下载会话中的文件': 'How to download files from this chat',
  '会话生成的文件（含图片 / PDF / 表格）需先发布为工作流产物才能下载：点「收集产物」让智能体整理本回合文件；已发布的产物在下方运行里点开，行尾即可分享保存。': "Files generated in this chat (images / PDFs / spreadsheets included) must be published as workflow artifacts before downloading: tap 'Collect artifacts' to have the agent gather this turn's files; published artifacts appear in the runs below — open one and tap Share to save.",
  '已发送收集指令，产物就绪后会出现在下方':
      'Collect request sent — artifacts will appear below when ready',
  // 早前批次（2026-11-14）：二进制产物不支持预览页。
  '该格式暂不支持预览，可点右上角分享保存到手机':
      'This format cannot be previewed. Tap Share at the top right to save it',
  '本会话没有工作流运行': 'No workflow runs in this conversation',
  '该运行没有事件与产物记录': 'No events or artifacts for this run',
  '（已截断）': ' (truncated)',
  '闲时任务': 'Off-peak task',
  '已加入闲时队列': 'Queued for off-peak execution',
  '运行在当前会话': 'runs in this conversation',
  '该产物没有可读的文本内容': 'This artifact has no readable text',
  '读取产物失败：': 'Failed to read artifact: ',
  // 本周审查实锤的英文泄漏补齐（工作流/compact/
  // goalVerify/语音/子代理分页/任务状态）。
  '排队中': 'Queued',
  '已停止': 'Stopped',
  // 修订链（supersededBy，官方 zh-CN.ts:6885/6890-6891/6523 对位）。
  '已被替代': 'Superseded',
  '工作流已被替代': 'Workflow superseded',
  // ② 逐条停止子代理（官方 stopSubagent；failed ACK 词表人话映射）。
  '该子代理已不在运行（可能刚好结束）':
      'This subagent is no longer running (it may have just finished)',
  '没有找到这个子代理任务': 'Subagent task not found',
  '停止失败：': 'Stop failed: ',
  // ① 上下文组成下钻（v4/conversation/contextComposition）。
  '上下文组成': 'Context composition',
  '组成明细': 'Details',
  '当前会话暂无可用的上下文组成（桌面端可能刚重启）': 'No context composition available for this session (the desktop may have just restarted)',
  '草稿预演': 'Draft preview',
  '最近请求': 'Last request',
  '剩余': 'free ',
  '服务商口径': 'Provider count',
  // ③ 会话永久删除（PIN 防呆三段流）。
  '永久删除': 'Delete permanently',
  '正在核对删除范围…': 'Checking what will be deleted…',
  '无法预览删除范围': 'Cannot preview deletion scope',
  '正在永久删除…': 'Deleting permanently…',
  '删除失败': 'Deletion failed',
  '删除失败：': 'Deletion failed: ',
  '已永久删除「': 'Permanently deleted "',
  '未删除：': 'Not deleted: ',
  '删除未完成（部分数据已清理），可稍后重试继续':
      'Deletion incomplete (some data was cleaned); retry later to finish',
  '永久删除「': 'Permanently delete "',
  '」？': '"?',
  '」': '"',
  '该任务的会话数据已被彻底删除。':
      'The session data of this task has already been permanently deleted.',
  '将永久删除：任务本体（含子智能体 / 工作流子会话共 ': 'Will permanently delete: the task (including subagent/workflow child sessions, ',
  ' 个会话）与 ': ' sessions total) and ',
  ' 个文件。删除后不可恢复。': ' files. This cannot be undone.',
  '上次删除未完成，本次将继续清理剩余数据。':
      'A previous deletion did not finish; this run will continue cleaning up.',
  '以下内容将保留：': 'The following will be kept:',
  '产物': 'Artifact',
  '（被其他会话引用）': ' (referenced by another session)',
  '工作区文件、Git 记录、分享不受影响':
      'Workspace files, Git history and shares are unaffected',
  '继续（需验证 PIN）': 'Continue (PIN required)',
  '需要先设置 PIN': 'Set up a PIN first',
  '永久删除不可恢复。为防误删，请先在「设置 → 安全」开启应用锁（PIN 或系统锁屏均可），再回来执行永久删除。': 'Permanent deletion cannot be undone. To guard against accidents, enable the app lock (PIN or system screen lock) under "Settings → Security" first, then come back.',
  '输入 PIN 确认永久删除': 'Enter PIN to confirm permanent deletion',
  '该操作不可恢复，请输入应用锁 PIN 确认。':
      'This action cannot be undone. Enter your app-lock PIN to confirm.',
  'PIN 不正确，请重试': 'Incorrect PIN, try again',
  'PIN 不正确。尝试过多，请': 'Incorrect PIN. Too many attempts, wait ',
  '尝试过多，请': 'Too many attempts, wait ',
  '秒后再试': ' s before retrying',
  '确认删除': 'Confirm deletion',
  '继续（需系统验证）': 'Continue (device unlock required)',
  '删除结果未知，请刷新任务列表核对':
      'Deletion result unknown — refresh the task list to verify',
  '应用锁数据已损坏（PIN 材料缺失或无效），验证已被跳过。请重新设置 PIN 码，或切换到其他解锁方式。': 'App lock data is damaged (PIN material missing or invalid); verification was skipped. Set a new PIN or switch to another unlock method.',
  '没有找到该任务的会话数据（可能已被删除）':
      'Session data for this task was not found (it may already be deleted)',
  '该任务仍有工作在运行（或有待处理输入），先停止后再删':
      'Work is still running on this task (or input is pending). Stop it first',
  '会话正被其他程序占用（例如桌面端另一窗口打开着它）':
      'The session is held by another process (e.g. another desktop window)',
  '任务已不在归档状态，请先归档后再永久删除':
      'The task is no longer archived; archive it before deleting permanently',
  '删除范围已发生变化（预览后有新内容），请重新预览':
      'The deletion scope changed (new content after preview); preview again',
  '暂时无法完成删除，稍后重试': 'Cannot complete the deletion right now; retry later',
  '看板类产物暂不支持在手机查看': 'Dashboard artifacts cannot be viewed on the phone yet',
  '内容过长已截断': 'Content too long — truncated',
  '压缩被拒绝：': 'Compaction rejected: ',
  '连接中断，消息未发出，正文已放回输入框':
      'Connection lost — message not sent; text restored to the input box',
  '发送结果未知（连接抖动），稍后可点「重新核对」确认':
      'Send result unknown (connection hiccup) — tap Recheck later to confirm',
  '重启后无法自动核对，请对照电脑端确认':
      'Cannot auto-verify after restart. Please check on the desktop',
  '未连接电脑，暂不能压缩上下文': 'Not connected to the desktop — cannot compact context yet',
  '本会话由分支创建': 'This conversation was created from a branch',
  '上下文已压缩': 'Context compacted',
  '目标已完成，任务结束': 'Goal completed, task finished',
  '目标未完成，任务继续': 'Goal not met, task continues',
  '此设备 CPU 不支持当前语音服务': 'This device CPU is not supported by the voice service',
  '前天': 'The day before yesterday',
  '3 天前': '3 days ago',
  // 单数英文（英文界面出现「1 days ago」）：exact 表先于
  // ^(\d+) 天前$ 模式命中，补两条单数档；复数仍走模式。
  '1 天前': '1 day ago',
  '1 天后': 'In 1 day',
  // 套餐类型徽标：此前硬编码中文直出，英文界面
  // 残留；子代理分组头三词条本已有译，渲染点补 tr() 即可。
  '个人': 'Individual',
  '团队': 'Team',
  '免费': 'Free',
  '更早': 'Earlier',
  '其他': 'Other',
  '团队套餐': 'Team Plan',
  '保存失败：任务不存在或没有可更新的字段': 'Save failed: task not found or nothing to update',
  '请选择每周的运行日': 'Pick the weekdays to run',
  '提示词不能为空': 'Prompt cannot be empty',
  '标题不能为空': 'Title cannot be empty',
  '维持现状（不可改）': 'Unchanged (read-only)',
  '分 时 日 月 周（如 */5 * * * *）': 'min hour day month weekday (e.g. */5 * * * *)',
  '到点执行的任务指令': 'Instructions to run on schedule',
  '任务标题': 'Task title',
  '几号': 'Day of month',
  '第几分钟': 'At minute',
  '间隔小时': 'Interval (h)',
  '间隔分钟': 'Interval (min)',
  '自定义 cron': 'Custom cron',
  '每 N 小时': 'Every N hours',
  '每 N 分钟': 'Every N minutes',
  '调度': 'Schedule',
  '提示词': 'Prompt',
  '编辑定时任务': 'Edit scheduled task',
  // 宽屏新建任务行 / visualize 卡片 / 子代理行内覆盖 chips
  '新建任务': 'New task',
  '可视化': 'Visualization',
  '思考·继承': 'Thinking · inherit',
  '未能定位该可视化所属的轮次': 'Could not locate the turn for this visualization',
  '该可视化文件不在本轮文件变更里，手机暂无法读取（桌面端可直接查看）':
      "This visualization file is not in this turn's file changes; "
      'the phone cannot read it yet (view it on desktop)',
  '该文件非本轮新建（只送变更片段），暂无法渲染':
      'File was not created in this turn (only changed lines are sent); '
      'cannot render yet',
  '读取失败：': 'Read failed: ',
  '自定义': 'Custom',
  '内置': 'Built-in',
  '在线': 'Online',
  '离线': 'Offline',
  '账号下还没有电脑在线\n请在电脑端 ZCode 开启手机连接（3.16+），或用同一账号登录桌面端': 'No computers online for this account\nEnable phone connection in ZCode on your computer (3.16+), or sign in to the desktop with the same account',
  '重命名电脑': 'Rename computer',
  '保存': 'Save',
  '添加账号': 'Add account',
  '备注名（可选）': 'Label (optional)',
  '如 主号、备用': 'e.g. Primary, Backup',
  '移除该账号': 'Remove account',
  '切换官方套餐来源': 'Switch official plan source',
  '已清空，点保存将关闭外部订阅，或点下方重新添加':
      'Empty. Tap Save to disable external quotas, or add one below.',
  '最多可添加 20 个外部订阅账号': 'Up to 20 external quota accounts are supported',
  '没有匹配的项目': 'No matching projects',
  '当前工作区': 'Current workspace',
  '无项目对话': 'No-project conversation',
  '需先在电脑端创建一个无项目对话': 'Create a no-project conversation on your computer first',
  '不归属任何项目，出现在「任务」列表': 'Not part of any project; shown in the Tasks list',
  '按住右侧手柄拖动调整；顺序保存在本机（与桌面端各自独立）': 'Drag the handle on the right to reorder. Saved only on this device (independent of desktop).',
  '立即运行': 'Run now',
  '暂停': 'Pause',
  '恢复': 'Resume',
  '重启': 'Restart',
  '进行中': 'In progress',
  '已暂停': 'Paused',
  '失败': 'Failed',
  '未知': 'Unknown',
  '编辑': 'Edit',
  '将按': 'Runs',
  '即将运行': 'Due soon',
  '1 分钟内': 'In under a minute',
  '下一题（已有作答时）': 'Next question (after answering)',
  '电脑备注名（可选）': 'Computer nickname (optional)',
  '如：书房台式机': 'e.g. Study desktop',
  '添加（上下文/能力/技能）': 'Add (context, capabilities, skills)',
  '压缩上下文': 'Compact context',
  '复制这条回复': 'Copy this response',
  '新建分支并切换': 'Create branch and switch',
  '搜索消息和工具': 'Search messages and tools',
  '提问': 'User',
  'AI 回复': 'Assistant',
  '工具': 'Tool',
  '正则': 'Regex',
  '含思考': 'Thinking',
  '正则表达式无效': 'Invalid regular expression',
  '正则表达式过于复杂': 'Regular expression too complex',
  '继续往前搜': 'Search earlier',
  // pdf-preview-collect-1：PDF 应用内预览与收集产物完成直达提示
  'PDF 过大（超过 16MB），请点右侧分享按钮保存到手机打开':
      'PDF is too large (over 16 MB). Tap the share button to save and open it',
  '无法预览加密 PDF': 'Encrypted PDF cannot be previewed',
  '无法预览 PDF': 'Cannot preview PDF',
  '文档 · PDF': 'Document · PDF',
  '点按预览': 'Tap to preview',
  '当前未连接电脑，无法预览 PDF':
      'Not connected to a computer. Cannot preview the PDF.',
  '当前设备不支持应用内 PDF 预览，请在电脑端查看':
      'In-app PDF preview is unavailable on this device. View it on your computer.',
  '该 PDF 已不存在或无法读取':
      'This PDF no longer exists or cannot be read.',
  'PDF 在读取期间发生变化，请重试':
      'The PDF changed while being read. Try again.',
  '无法预览 PDF：文件为空或格式无效':
      'Cannot preview the PDF: the file is empty or invalid.',
  'PDF 路径无效或不受支持': 'The PDF path is invalid or unsupported.',
  'PDF 读取失败，请重试或在电脑端查看':
      'Failed to read the PDF. Try again or view it on your computer.',
  '该 PDF 已加密，暂不支持应用内预览，可点右上角分享打开':
      'This PDF is password-protected and cannot be previewed in-app. Tap share in the top right to open it',
  'PDF 预览失败，可点右上角分享保存到手机打开':
      'PDF preview failed. Tap share in the top right to save and open it',
  '分享到其他应用': 'Share to another app',
  '上一页': 'Previous page',
  '下一页': 'Next page',
  '收集的产物已就绪': 'Collected artifacts ready',
  '查看': 'View',
  '关闭产物就绪提示': 'Dismiss artifacts ready banner',
  '没有匹配结果': 'No matches',
  '没有匹配结果：多个词需同时出现在同一条消息':
      'No matches: all words must appear in the same message',
  '正在加载更早消息…': 'Loading earlier messages…',
  '正在同步最新消息…（当前显示本地缓存）': 'Syncing latest messages… (showing cached content)',
  '历史加载失败，点按重试': 'Earlier messages failed to load. Tap to retry',
  '源文件已失效，请重新选择': 'Source file unavailable. Select it again',
  '源文件已失效\n请重新选择': 'Source unavailable\nSelect again',
  ' · 源文件已失效，请重新选择': ' · Source file unavailable. Select it again',
  ' · 附件引用已失效，请重新选择':
      ' · This attachment reference is no longer valid. Select it again',
  '已上传': 'Uploaded',
  '上次发送结果未知，请核对会话后再决定是否重发': 'The previous send result is unknown. Check the conversation before sending again',
  '附件引用已失效，请重新选择':
      'This attachment reference is no longer valid. Select it again',
  '当前仅搜索已加载内容，运行结束后自动补查更早消息': 'Searching loaded content only. Earlier messages will be searched after the run finishes',
  '更早历史暂时不可用，当前仅显示已加载范围':
      'Earlier history is unavailable. Results cover loaded content only',
  '发送结果缺少有效状态，请核对会话后再试': 'The send result has no valid status. Check the conversation before retrying',

  // ── 2026-10-27 真机验收英文残留补全（输入栏/加号/语音/用量页）──
  '发送消息': 'Send message',
  '发送中…': 'Sending…',
  '运行中，发送将排队…': 'Running. Your message will be queued…',
  '上传文件': 'Upload file',
  '标注图片': 'Annotate image',
  '撤销': 'Undo',
  '清空': 'Clear all',
  '暂时取不回原图，稍后再试': 'Could not fetch the original image. Try again later',
  '暂无最近会话，先新建一个吧': 'No recent chat yet. Create one first',
  '添加上下文': 'Add context',
  '用量详情': 'Usage details',
  '选择技能': 'Select skill',
  '说完了': 'Done',
  '用原文': 'Use original',
  '直接用当前文字': 'Use current text',
  '检查一下再发送': 'Review before sending',
  '正在听你说（普通话，说完点下方按钮）': 'Listening (Mandarin). Tap the button below when done',
  '正在生成终稿…': 'Generating final text…',
  '正在整理成规范指令…': 'Turning speech into a clear instruction…',
  '（可编辑后发送）': '(Edit before sending)',
  '没听到内容，再试一次': 'Nothing heard. Try again',
  '语音输入不可用': 'Voice input unavailable',
  '整理功能需在设置里选提供商并填对应 API key（没有则直接用原文）。': 'Choose a provider and enter its API key in Settings to enable cleanup (otherwise the original text is used).',
  '口语整理未生效，已用原文（检查 API key/网络）':
      'Cleanup did not apply; original text used (check API key/network)',
  '当前设备无可用语音服务属预期；真机首次使用请确认麦克风权限。': 'Voice services being unavailable on this device is expected; on a phone, grant microphone permission on first use.',
  '使用统计': 'Usage stats',
  '应用用量': 'App usage',
  '每周用量': 'Weekly usage',
  '每日 Token 趋势': 'Daily token trend',
  '按模型趋势': 'Trend by model',
  '模型用量分布': 'Usage by model',
  '活动热力图': 'Activity heatmap',
  'Token 活动热力图': 'Token activity heatmap',
  '点击格子查看当日明细': 'Tap a cell to see that day’s details',
  '点击图表查看当日明细': 'Tap the chart to see that day’s details',
  '长按悬浮球：回到回合开始 / 收起输出': 'Long-press the floating button: jump to turn start / collapse turn output',
  '点击切片查看模型明细': 'Tap a slice to see model details',
  '今日': 'Today',
  '单日峰值': 'Peak day',
  '连续天数': 'Streak',
  '会话数': 'Sessions',
  '对话轮次': 'Turns',
  '使用时长': 'Active time',
  '最长会话': 'Longest session',
  '常用模型': 'Top models',
  '每月工具调用': 'Tool calls this month',
  '累计 Token': 'Total tokens',
  '缓存命中率': 'Cache hit rate',
  '统计指标': 'Metrics',
  '近 7 天': 'Last 7 days',
  '近 30 天': 'Last 30 days',
  '全部': 'All',
  '暂无活动数据': 'No activity yet',
  '暂无可展示的权益数据。': 'No entitlement data to show.',
  '暂无有效编程套餐。': 'No active coding plan.',
  '未找到已连接的编程套餐账号（桌面端登录智谱账号后可查看）。':
      'No coding-plan account connected. Sign in on the desktop to view usage.',
  '当前账号未开通 Start Plan（可切回个人套餐查看）。': 'This account has no Start Plan. Switch back to your individual plan to view usage.',
  '登录后查看剩余额度。': 'Sign in to view remaining quota.',
  '额度服务暂不可用，稍后重试。': 'Quota service unavailable. Try again later.',
  '剩余额度': 'Remaining quota',
  '可重置额度': 'Resettable quota',
  '额度重置': 'Quota reset',
  '5 小时窗口': '5-hour window',
  '5 小时额度重置': '5-hour quota reset',
  '周额度重置': 'Weekly quota reset',
  '活跃度统计': 'Activity stats',
  '已用': 'Used',
  '重置': 'Reset',
  '不足 1 分钟': 'Under 1 min',
  '分钟': 'min',
  '小时': 'hr',
  '按月': 'Monthly',
  '按季': 'Quarterly',
  '按年': 'Yearly',
  '续费': 'Renews',
  '到期': 'Expires',
  '5 小时': '5 hours',
  '周': 'week',
  '连接状态 · 点按看用量': 'Connection · Tap for usage',
  '此设备 CPU 不支持华为语音服务（模拟器/x86 设备属预期）': 'This device’s CPU is not supported by Huawei voice services (expected on emulators/x86)',
  '未授予麦克风权限（设置→应用→权限）':
      'Microphone permission not granted (Settings → Apps → Permissions)',
  '语音服务不可用：': 'Voice service unavailable: ',
  '语音服务未响应，请重试或改用键盘输入':
      'Voice service not responding. Try again or use the keyboard',
  '该会话归属其他项目目录，当前桌面版本无法从手机打开': 'This session belongs to a different project directory. The current desktop version cannot open it from the phone',
  '识别失败：': 'Recognition failed: ',
  '连接状态 · 上下文 ': 'Connection · Context ',
  ' · 点按看用量': ' · Tap for usage',
  '上下文来源（上次）': 'Context sources (last)',
  '重置5小时额度': 'Reset 5-hour quota',
  '（桌面需访问账号服务获取用量，网络不佳时会超时）': '(Usage requires the desktop account service and may time out on slow networks)',
  '5小时额度': '5-hour quota',
  '工具调用': 'Tool calls',
  '消息': 'Messages',
  '技能': 'Skills',
  '系统提示词': 'System prompt',
  '模型（默认继承）': 'Model (inherit default)',
  '选择模型': 'Select model',
  '思考强度（默认继承）': 'Thinking level (inherit default)',
  '继承默认': 'Inherit default',
  '共': 'Total',
  '区间合计': 'Range total',
  '重置成功': 'Reset successful',
  '重置失败，请重试': 'Reset failed. Try again',
  '重置会立即清空对应窗口的已用额度；每次消耗 1 次重置机会。': 'Reset immediately clears usage for that window; each reset consumes one reset credit.',
  // 重置额度：失败原因、到期提示与会话页用量卡的确认文案
  '重置请求超时，请检查网络后重试': 'The reset request timed out. Check your network and try again',
  '操作太频繁，请稍后再试': 'Too many requests. Try again later',
  '重置请求编号无效，请重试': 'Invalid reset request ID. Try again',
  '电脑端未登录编程套餐账号，请先在电脑端登录后重试':
      'The desktop app is not signed in to a Coding Plan account. Sign in on the desktop first, then try again',
  '电脑端没有可用的编程套餐账号': 'No Coding Plan account is available on the desktop',
  '服务端拒绝了本次重置，请下拉刷新额度后重试；仍失败请在电脑端确认套餐登录状态':
      'The server rejected this reset. Pull to refresh your quota and try again; if it still fails, check the plan sign-in on the desktop',
  '当前账号没有可重置的编程套餐，请到电脑端确认套餐状态':
      'This account has no Coding Plan to reset. Check the plan status on the desktop',
  '登录已失效，请在电脑端重新登录后重试':
      'Your session has expired. Sign in again on the desktop and retry',
  '重置机会已过期，已更新额度状态': 'This reset credit has expired. Quota status updated',
  '重置机会已过期，当前没有可用的重置机会':
      'This reset credit has expired. No reset credits are available right now',
  // 核销前对账把请求拦下时的原因
  '上一次重置还在处理中，请稍候': 'The previous reset is still in progress. Please wait',
  '暂时无法确认上一次重置的结果，请稍后重试':
      'Unable to confirm the result of the previous reset. Try again later',
  '上一次重置已生效，无需重复操作':
      'The previous reset already went through. No need to repeat it',
  '重置机会已用完或已过期，已更新额度状态':
      'The reset credits are used up or expired. Quota status updated',
  '重置中…': 'Resetting…',
  // 用量页确认框：标题整句翻译，说明句里的窗口名先译再拼。
  '本周额度': 'weekly quota',
  '5 小时额度': '5-hour quota',
  '重置本周额度？': 'Reset weekly quota?',
  '重置 5 小时额度？': 'Reset 5-hour quota?',
  // ── 任务主页：时间桶渐进披露 / 批量操作 ──
  '取消': 'Cancel',
  '归档': 'Archive',
  '标已读': 'Mark as read',
  '选择任务': 'Select tasks',
  '多选任务批量归档/标已读/删除':
      'Select multiple tasks to archive, mark read, or delete in bulk',
  '选中的任务将被永久删除，不可恢复。':
      'The selected tasks will be permanently deleted. This cannot be undone.',
  // ── 会话富卡片优化批（#11 Plan Mode 计划卡）──
  // 官方 planTool.panel 词表对位（zh-CN.ts:6798/6811/6810/6812）。
  '计划': 'Plan',
  '查看完整计划': 'View full plan',
  '复制计划': 'Copy plan',
  '计划已复制': 'Plan copied',
  // ── 验收修复+优化批 ──
  // Bug B：ExitPlanMode 批准选项词表（interaction_banner _optionLabelZh
  // 之外的 UI 侧词条同步）。
  '批准': 'Approve',
  '批准计划': 'Approve plan',
  '继续规划': 'Keep planning',
  '拒绝计划': 'Reject plan',
  // Bug Q/R：用量页超时人话。
  '网络不佳，加载超时': 'Network issue, load timed out',
  // F：批量操作二次确认。
  '标为已读': 'Mark as read',
  '已读': 'Read',
  '任务将移入归档，可在归档列表恢复。': 'Tasks will be moved to archive and can be restored from the archive list.',
  '未读标记将被清除。': 'Unread markers will be cleared.',
  // A：审批卡收起+大 diff 折叠。
  '待处理，点击展开': 'Pending, tap to expand',
  '暂时收起': 'Minimize',
  '显示全部行': 'Show all lines',
  // P：子代理页重排。
  // C/D：任务主页。
  '以前': 'Earlier',

  // ── 全应用文案本地化 ──
  // 各路报告双表 0 命中的漏网串补齐；分组注释标报告来源。
  // 任务主页/任务中心/归档。
  '凭据已失效（桌面可能刷新了二维码）':
      'Credentials expired (the desktop may have refreshed the QR code)',
  '重新扫码': 'Rescan QR code',
  '已被其他手机页接管': 'Taken over by another phone session',
  '强制接管': 'Force take over',
  '等待桌面端确认…（ZCode 需保持运行）':
      'Waiting for the desktop to confirm… (ZCode must be running)',
  '连接中断，自动重连中…': 'Connection lost — reconnecting…',
  '任务列表加载失败\n检查电脑端连接后重试':
      'Failed to load the task list\nCheck the computer connection and retry',
  '还没有任务\n点下方「新建任务」开始对话':
      'No tasks yet\nTap “New task” below to start a conversation',
  '还没有任务\n点右下角「新建」开始对话':
      'No tasks yet\nTap “New” at the bottom right to start a conversation',
  '选择一个项目开始': 'Select a project to start',
  '选择一个工作区开始': 'Select a workspace to start',
  '桌面端没有打开的工作区\n在电脑上用 ZCode 打开一个项目文件夹': 'No open workspaces on the desktop\nOpen a project folder in ZCode on your computer',
  '正在连接工作区…': 'Connecting to workspace…',
  '首次切换到该工作区需要唤醒，可能要等一会': 'First switch to this workspace needs to wake it up — this may take a moment',
  '正在同步任务索引…': 'Syncing task index…',
  '该工作区暂无活跃进程——显示历史任务，点开会话时将自动唤醒': 'No active process in this workspace — showing past tasks; opening a conversation will wake it up',
  '其他工作区': 'Other workspaces',
  '未命名项目': 'Unnamed project',
  '该电脑还在重连，稍后从列表点开':
      'This computer is still reconnecting — open it from the list later',
  '正在重连，稍后打开': 'Reconnecting — it will open shortly',
  '正在搜索对话内容…': 'Searching conversation content…',
  '对话内容搜索暂不可用，已按标题/预览匹配':
      'Full-text search unavailable; matched by title/preview',
  '标为未读': 'Mark as unread',
  '移动到项目…': 'Move to project…',
  '会话 ID 已复制': 'Session ID copied',
  '从列表移入归档，可通过撤销恢复': 'Moves to the archive; you can undo to restore',
  '加入目录并移动？': 'Add the folder and move?',
  '加入并移动': 'Add and move',
  '任务归属数据未就绪，稍后再试': 'Task ownership data is not ready yet. Try again later',
  '没有可移动到的项目': 'No projects to move to',
  '工作区切换未完成，请稍后重试': 'The workspace switch did not finish. Try again later',
  '新建对话': 'New conversation',
  '搜索项目或路径': 'Search projects or paths',
  '搜索标题 / 预览 / 对话内容': 'Search titles / previews / messages',
  '调整项目顺序': 'Reorder projects',
  '删除任务': 'Delete task',
  '归档的任务不在任务列表显示；可恢复或删除': 'Archived tasks are hidden from the task list; restore or delete them here',
  '部分任务已不在归档态，跳过': 'Some tasks are no longer archived; skipped',
  '任务将从任务列表和归档列表中移除（官方同款语义，不可恢复）。': 'The task will be removed from both the task list and the archive (same as the desktop; this cannot be undone).',
  '删除全部归档任务': 'Delete all archived tasks',
  // 归档语境的「恢复」是 Restore（官方词），不能沿用会话语境
  // 的 Resume——归档页按钮换独立键。
  '恢复任务': 'Restore task',
  // M3：设置/账号/配对/登录页面族。
  '删除后需要重新登录才能连接该账号的电脑。':
      'You will need to sign in again to connect this account’s computers.',
  '已重命名': 'Renamed',
  '仅移除本机保存的连接档案，不影响电脑端。需要时可重新扫码添加。': 'Only the locally saved connection profile is removed; the computer is not affected. You can scan again to re-add it.',
  '被其他设备接管': 'Taken over by another device',
  '凭据失效，需重扫': 'Credentials expired — rescan required',
  '切换失败，请稍后重试': 'Switch failed. Try again later',
  '无法切换': 'Cannot switch',
  '切换分支？': 'Switch branch?',
  '切换': 'Switch',
  '该工作区不是 git 仓库': 'This workspace is not a git repository',
  '暂无本地分支': 'No local branches',
  '分支名，如 feature/x': 'Branch name, e.g. feature/x',
  '有未提交改动会被切分支覆盖——请先在桌面端提交或暂存，再回来切换': 'Uncommitted changes would be overwritten — commit or stash them on the desktop first, then switch',
  '有未跟踪的新文件会被切分支覆盖——请先在桌面端提交或暂存，再回来切换': 'Untracked new files would be overwritten — commit or stash them on the desktop first, then switch',
  '仓库里有未解决的冲突——请先在桌面端处理': 'The repository has unresolved conflicts — resolve them on the desktop first',
  '另一个 git 操作正在进行中，请稍后重试':
      'Another git operation is in progress. Try again later',
  '目标分支正被另一个 worktree 占用':
      'The target branch is checked out in another worktree',
  '目标分支不存在——列表可能过期，请刷新后重试':
      'Target branch not found — the list may be stale. Refresh and retry',
  '分支名已存在': 'A branch with this name already exists',
  '分支名不合法（含空格/特殊字符/中文斜杠等）': 'Invalid branch name (spaces / special characters / Chinese slashes, etc.)',
  '链接无效：需要桌面端生成的完整远控链接（含 sid/hash/t 参数）': 'Invalid link: a complete remote-control link generated by the desktop is required (with sid/hash/t parameters)',
  '引导：插入到下一轮工具调用后生效': 'Guide: takes effect after the next tool call',
  '队列——排队等回合结束依次发送': 'Queue — sent one by one after the turn ends',
  '引导——插到下一轮工具调用后运行': 'Guide — inserted to run after the next tool call',
  '听写后自动整理成规范指令，可一键回退原文': 'Dictation is cleaned up into clear instructions automatically; revert to the original with one tap',
  '已设置（key 仅存本机）': 'Set (the key is stored only on this device)',
  'DeepSeek（按量计费（极便宜））': 'DeepSeek (pay-as-you-go, very cheap)',
  'Kimi（按量计费（极便宜））': 'Kimi (pay-as-you-go, very cheap)',
  'DeepSeek API key（整理用）': 'DeepSeek API key (for cleanup)',
  'Kimi API key（整理用）': 'Kimi API key (for cleanup)',
  'open.bigmodel.cn 的 API key': 'API key from open.bigmodel.cn',
  'platform.deepseek.com 的 API key': 'API key from platform.deepseek.com',
  'platform.moonshot.cn 的 API key（国内站）':
      'API key from platform.moonshot.cn (China site)',
  // 消息渲染链（工具状态词/反馈/分支/代码复制）。
  '等待中': 'Waiting',
  '已拒绝': 'Rejected',
  '已执行': 'Executed',
  '思考 · 持续了几秒': 'Thought for a few seconds',
  '几秒': 'a few seconds',
  '该行缺少协议标识，反馈仅本地保留':
      'This row lacks a protocol ID; feedback is kept locally only',
  '该行缺少协议标识，无法创建分支': 'This row lacks a protocol ID; a branch cannot be created',
  '已从此处创建分支': 'Branched from here',
  '分支会话': 'Branched session',
  '代码已复制': 'Code copied',
  // 输入与发送链。
  '子智能体工作记录 · 只读': 'Subagent activity · read-only',
  '上传失败，点此重试': 'Upload failed — tap to retry',
  '待发': 'Pending',
  // 语音失败态两段字面量在源码相邻拼接成整串，整串入表（拆分 Text 会
  // 改布局）。
  '当前设备无可用语音服务属预期；真机首次使用请确认麦克风权限。整理功能需在设置里选提供商并填对应 API key（没有则直接用原文）。': 'Voice services being unavailable on this device is expected; on a phone, grant microphone permission on first use. Choose a provider and enter its API key in Settings to enable cleanup (otherwise the original text is used).',
  '关闭自动发送': 'Turn off auto-send',
  '回合结束后自动发送': 'Auto-send when the turn ends',
  '编辑排队消息': 'Edit queued message',
  '正在获取额度…': 'Fetching quota…',
  '压缩上下文？': 'Compact context?',
  '将把当前对话历史压缩为摘要以释放上下文空间。压缩后早期消息的原文不再可用。': 'The current conversation history will be compressed into a summary to free up context. After compaction, the original text of earlier messages is no longer available.',
  '已发起上下文压缩': 'Context compaction started',
  // 弹层与杂项（审批卡/Goal/自动化/台账/子代理）。
  '执行计划？': 'Approve this plan?',
  '等待你的输入': 'Waiting for your input',
  '处理中…': 'Processing…',
  '附言输入': 'Add a note',
  '反馈（可选）': 'Feedback (optional)',
  '展开明细': 'Expand details',
  '收起明细': 'Collapse details',
  '推进': 'Advance',
  '推进目标': 'Advance goal',
  '验证中': 'Verifying',
  '已达成': 'Achieved',
  '未满足': 'Not met',
  '该任务已在运行': 'This automation is already running',
  '已复制 200 条内台账文本': 'Copied the latest 200 ledger entries',
  '子智能体加载失败': 'Failed to load subagents',
  // 文件卡与回滚。
  '回滚': 'Roll back',
  '已回滚': 'Rolled back',
  '回滚到本轮前': 'Roll back to before this turn',
  '当前不支持回滚（文件已越过安全边界）':
      'Rollback is not supported (files have passed the safety boundary)',
  '当前不支持回滚（部分文件已越过安全边界）':
      'Rollback is not supported (some files have passed the safety boundary)',
  '撤销本轮文件修改？': 'Undo this turn’s file changes?',
  '回滚本轮文件修改？': 'Roll back this turn’s file changes?',
  '已回滚本轮安全文件': 'Rolled back this turn’s safe files',
  '（无明细）': '(no details)',
  // 设置页版本行三段前缀（pattern 要求捕获非空，裸前缀不命中）。
  '本机 ': 'Local ',
  '桌面端 ': 'Desktop ',
  ' · 桌面端 ': ' · Desktop ',
  // FGS 常驻通知文案（经 tr 在拼装前本地化）。
  '未连接': 'Not connected',
  '连接异常': 'Connection error',
  '等待桌面端': 'Waiting for desktop',
  '凭据失效，请重新扫码': 'Credentials expired — please rescan',
  '无任务运行': 'No tasks running',
  '已连接 · 保持后台实时通知': 'Connected · background notifications active',
  '域名解析失败，正在重试': 'DNS resolution failed — retrying',
  '连接中继服务器超时，正在重试': 'Relay server timeout — retrying',
  '连接被拒绝，正在重试': 'Connection refused — retrying',
  '账号鉴权失败': 'Account authentication failed',
  '账号登录凭据已失效': 'Account sign-in credentials have expired',
  '中继服务暂不可用': 'Relay service temporarily unavailable',
  '等待桌面端上线': 'Waiting for the desktop to come online',
  '连接失败，正在重试': 'Connection failed — retrying',
  // 重置礼包弹层行副标题的零机会兜底。
  '0 次': 'No reset credits',
  // 闲时执行与后台工作面板新增文案。
  '总用量': 'Total',
  '按模型': 'By model',
  '色=当日用量最高模型': 'Color = top model of the day',
  '已打开会话——要定位到产生通知的消息吗？': 'Conversation opened. Jump to the message that triggered this notification?',
  '定位': 'Jump',
  '该消息在更早的历史中，请上滑加载':
      'That message is in earlier history — scroll up to load more',
  // 账号关联可见性。
  '重命名账号': 'Rename account',
  '如「公司订阅」「个人号」（仅本机保存）':
      'e.g. "Work subscription", "Personal" (saved on this device only)',
  '跟随当前账号': 'Follows current account',
  '账号已删除': 'Account deleted',
  '已删除账号': 'Deleted',
  '当前账号': 'Current account',
  // 多电脑任务聚合。
  '首页显示其他电脑任务': "Show other computers' tasks on home",
  '来自本地缓存快照（可能过期，会标注缓存时间）；不额外连接电脑': 'From local cache snapshots (may be stale; cached time shown). No extra connections',
  '缓存快照': 'Cached snapshot',
  '（无标题任务）': '(untitled task)',
  '缓存于 ': 'Cached ',
  '加载失败，请稍后重试': 'Failed to load. Try again later',
  '相关消息不在当前已加载范围': 'The message is outside the loaded range',
  // usage 异常人话三条（此前 EN 走 '加载失败：X' 混排）。
  '网络连接不可用，请检查网络': 'Network unavailable. Check your connection',
  '数据为空，请稍后重试': 'No data yet. Try again later',
  // 添加账号语义收敛。
  '账号已添加，当前账号未变': 'Account added. Current account unchanged.',
  '改绑这台电脑的账号？': 'Change the account bound to this computer?',
  '改绑': 'Change',
  '该电脑当前绑定「': 'This computer is bound to “',
  '」，将改为「': '” and will change to “',
  '」。改绑后旧账号在此电脑上的连接会失效，需要用旧账号时可再改绑回来。': '”. The old account’s connection on this computer will stop working. You can switch back later.',
  // 全面审查后各修复面新增文案。
  '该电脑已在另一台设备上打开': 'This computer is already open on another device',
  '电脑端窗口里没有打开这个工作区：请在电脑上点开它，或切换到其他工作区':
      'This workspace isn\'t open in the desktop window. Open it on your computer, or switch to another workspace.',
  '打开工作区超时：电脑未及时响应，请确认电脑端 ZCode 正在运行后重试':
      'Opening the workspace timed out: the computer did not respond in time. Make sure ZCode is running on the computer, then try again.',
  '打开工作区失败：桌面端运行时未就绪，稍后会自动重试':
      'Failed to open the workspace: the desktop runtime is not ready yet. It will retry automatically.',
  '打开工作区失败：桌面端拒绝了打开请求，请稍后重试或切换工作区':
      'Failed to open the workspace: the desktop rejected the request. Try again later or switch to another workspace.',
  '打开工作区失败：连接异常，请重试':
      'Failed to open the workspace: connection problem. Try again.',
  '打开工作区超时，请稍后重试': 'Opening the workspace timed out. Please try again later.',
  '发送结果未知，稍后会自动重试': 'Send result unknown; it will retry automatically',
  '当前档不可用，已按默认档显示': "This level isn't available; showing the default",
  '加载中…': 'Loading…',
  '加载更多': 'Load more',
  '工作流': 'Workflow',
  '等待补全': 'Awaiting completion',
  '后台': 'Background',
  '前台': 'Foreground',
  '不可写盘（配置由来源文件维护）': 'Not writable (config maintained by its source file)',
  '系统通知权限未开启，审批提醒无法生效；请在系统设置中允许通知后重试':
      'Notification permission is off; approval alerts cannot work. '
      'Allow notifications in system settings and try again.',
  // 早前批次：冷启动权限复查回弹+语音 iOS 错误码人话（词表补录）。
  '系统通知权限已被关闭，审批提醒已停用；请在系统设置中允许通知后重新开启':
      'Notification permission was turned off, so approval alerts are '
      'disabled. Allow notifications in system settings and turn alerts '
      'back on.',
  '语音识别权限未开启，请在系统设置中允许本应用访问语音识别':
      'Speech recognition permission is off. Allow this app to use speech '
      'recognition in system settings.',
  '连接该账号的电脑': "Connect this account's computers",
  '连接非官方服务器？': 'Connect to a non-official server?',
  '继续连接': 'Continue connecting',
  '提交中…': 'Submitting…',
  '已到': 'Due now',
  // V1 配对非官方域确认（拆段渲染，两段各成键）。
  '该链接的服务器不是官方 zcode.z.ai（当前：': 'This link points to a server other than the official zcode.z.ai (current: ',
  '）。仅当你明确知道该服务器可信时才继续；连接后消息与凭据会发往该服务器。':
      '). Continue only if you know this server is trustworthy; '
      'your messages and credentials will be sent to it.',
  // 关于页明文缓存披露 + 清除动作。
  '任务与用量快照、会话缓存以明文 JSON 存于应用私有目录，不参与系统备份；可随时清除，重新打开各页面时自动重建。':
      'Task and usage snapshots and conversation caches are stored as '
      'plain JSON inside the app-private directory and are never included '
      'in system backups; you can clear them anytime — pages reload them '
      'on next open.',
  '清除本地缓存': 'Clear local cache',
  '删除任务/会话快照与通知台账；不影响草稿、排队消息、账号与设置':
      'Deletes task/conversation snapshots and the notification ledger; '
      'drafts, queued messages, accounts and settings are untouched',
  '清除本地缓存？': 'Clear local cache?',
  '将删除本机的任务/会话快照与通知台账（明文 JSON 缓存），重新打开各页面时会重新加载；不会删除草稿、排队消息、账号与设置。':
      'This deletes on-device task/conversation snapshots and the '
      'notification ledger (plain-JSON caches); pages reload their data '
      'on next open. Drafts, queued messages, accounts and settings are '
      'not deleted.',
  '清除': 'Clear',
  '已清除本地缓存': 'Local cache cleared',
  // 工作流产物图片预览。
  '图片过大（超过 16MB），暂不支持预览':
      'Image too large (over 16 MB); preview is not supported yet',
  '该产物没有可读的内容': 'This artifact has no readable content',
  '图片解码失败：该格式不受支持': 'Image decoding failed: this format is not supported',
  // 工作流运行控制。
  '配置': 'Configure',
  '已发起恢复，新事件稍后出现在时间线': 'Resume requested; new events will appear shortly',
  '配置运行': 'Configure run',
  '调整可能生成新运行并停止旧运行，历史保留可回看': 'Adjusting creates a new run and stops the old one; history stays viewable',
  '未调整（沿用当前设置）': 'Unchanged (keep current settings)',
  '会话模型（回默认）': 'Session model (reset to default)',
  '不再单独指定，跟随会话当前模型': 'No longer overridden; follows the session model',
  '模型目录暂不可用，仍可直接回默认':
      'Model catalog unavailable; you can still reset to default',
  '并发上限': 'Concurrency limit',
  '不填=保持当前设置': 'Leave empty to keep current setting',
  '已清空=恢复默认并发': 'Cleared = reset to default concurrency',
  '至少为 1': 'Must be at least 1',
  '清除改动': 'Clear change',
  '已提交调整': 'Adjustment submitted',
  '当前会话运行时不支持此操作（旧版 CLI 或动态工作流未开启）': 'Not supported by this session runtime (older CLI or dynamic workflows disabled)',
  '找不到该运行（可能已被清理）': 'Run not found (it may have been cleaned up)',
  '该运行不可恢复（仅已取消或被中断的失败可恢复）': 'This run cannot be resumed (only cancelled or interrupted-failed runs can)',
  '该运行已被新运行替代': 'This run has been superseded by a new run',
  '该运行已在运行中': 'This run is already running',
  '工作流脚本缺失（文件已被移动或删除）': 'Workflow script missing (moved or deleted)',
  '脚本内容与原运行不匹配，拒绝恢复':
      'Script no longer matches the original run; resume refused',
  '脚本编译失败': 'Script compilation failed',
  '该运行不支持调整配置': 'This run does not support configuration changes',
  '设置没有变化': 'No settings changed',
  '所选模型不可用': 'Selected model is unavailable',
  '动态工作流端口缺席（旧版 CLI 或灰度未开）':
      'Dynamic workflow port unavailable (older CLI or feature flag off)',
  '新运行启动失败': 'Failed to start the new run',
  // 后台 Bash 输出详情页（bg-bash-output-1）。
  '已超时': 'Timed out',
  '复制输出': 'Copy output',
  '输出已复制': 'Output copied',
  '读取输出失败': 'Failed to read output',
  '读取输出失败，已保留上次内容': 'Failed to read output; last content kept',
  '输出暂不可用（任务记录不在内存中）': 'Output unavailable (task record not in memory)',
  '当前桌面版本不支持查看输出': 'This desktop version does not support viewing output',
  // ZPocket v1.8.0 自研功能词条
  '已保存产物': 'Saved artifacts',
  '查看已保存到手机的文件与路径记录': 'View files and paths saved to your phone',
  '清空记录': 'Clear history',
  '暂无保存记录。保存工作区产物或对话附件后，将自动归集到这里。':
      'No saved artifacts yet. Files saved from workspace or chat will appear here.',
  '系统相册/SAF 路径请前往文件管理器查看':
      'Please open SAF/Gallery paths in your system file manager',
  '移除记录': 'Remove entry',
  '快捷指令': 'Quick prompts',
  '恢复默认': 'Reset defaults',
  '添加常用指令…': 'Add a quick prompt…',
  '工作区文件': 'Workspace files',
  '输入路径关键字或扩展名（如 .md / main）…':
      'Filter by path keyword or extension (e.g. .md / main)…',
  '未找到匹配文件，请更换关键字试试': 'No matching files found. Try another keyword.',
  '拒绝并说明': 'Decline & reply',
  '输入拒绝原因…': 'Enter reason for declining…',
  '附言发送失败，请打开会话补充说明': 'Reply failed to send; open the chat to follow up',
  '当前未连接到电脑': 'Not connected to a computer',
  '确认清空全部已保存产物记录？（不会删除手机里的实际文件）':
      'Clear all saved artifact records? (Actual files on your phone will not be deleted)',
  '先分析原因，暂不修改代码': 'Analyze the root cause first without modifying code',
  '跑一下相关单元测试并总结结果': 'Run the relevant unit tests and summarize the results',
  '列出本次修改的所有文件与改动摘要': 'List all modified files and summarize the changes',
  '用更简洁的方式重构刚才的代码': 'Refactor the code above to be cleaner and simpler',
  '检查是否有边界条件或潜在 bug': 'Check for edge cases or potential bugs',
  // v1.0.10：项目排序跟随桌面 + 已保存工作流一键启动 + 首页用量速览与外部订阅额度。
  '恢复跟随桌面': 'Follow desktop',
  '已恢复跟随桌面顺序': 'Restored desktop project order',
  '默认跟随桌面端侧栏顺序；按住右侧手柄拖动可改为本机自定义顺序':
      'Follows desktop sidebar order by default; drag handles to set a custom order on this device',
  '当前为本机自定义顺序；拖动可继续调整，或点右上角恢复跟随桌面':
      'Using a custom order on this device; drag to reorder or tap above to follow desktop',
  '已保存工作流': 'Saved workflows',
  '正在加载已保存工作流…': 'Loading saved workflows…',
  '当前桌面端版本不支持已保存工作流，请升级桌面端后再试':
      'This desktop version does not support saved workflows. Upgrade desktop and retry.',
  '加载已保存工作流失败，请确认桌面端在线后重试':
      'Failed to load saved workflows. Check desktop connection and retry.',
  '暂无已保存工作流': 'No saved workflows',
  '在桌面端运行并保存工作流后，可在此一键启动':
      'Save a workflow on desktop to launch it here with one tap',
  '当前项目': 'Current project',
  '全局工作流': 'Global workflows',
  '运行': 'Run',
  '开始运行': 'Start run',
  '此参数为必填项': 'This parameter is required',
  '请输入有效数字': 'Enter a valid number',
  '请输入有效的 JSON 格式': 'Enter valid JSON',
  '当前未连接到活跃工作区，请先打开工作区后再试':
      'No active workspace connected. Open a workspace and retry.',
  '当前桌面端环境未启用动态工作流功能':
      'Dynamic workflows are not enabled on this desktop.',
  '工作流名称格式无效': 'Invalid workflow name',
  '未找到该工作流，请刷新列表后重试':
      'Workflow not found. Refresh the list and retry.',
  '工作流参数校验未通过，请检查填写内容':
      'Workflow arguments failed validation. Check your input.',
  '工作流脚本编译失败，请在桌面端检查脚本内容':
      'Workflow script failed to compile. Check the script on desktop.',
  '会话忙，请稍后重试': 'Session is busy. Try again shortly.',
  '工作流启动失败，请稍后重试': 'Failed to start workflow. Try again later.',
  '启动工作流失败，请稍后重试': 'Failed to start workflow. Try again later.',
  '用量速览': 'Usage quick view',
  '刷新额度': 'Refresh quota',
  '配置外部订阅额度': 'Configure external quotas',
  '官方': 'Official',
  '正在拉取官方额度…': 'Fetching official quota…',
  '桌面离线，暂无法读取官方订阅额度':
      'Desktop offline — official subscription quota unavailable',
  '未连接该账号电脑，连上后自动缓存':
      'No online computer for this account — caches automatically when connected',
  '直连': 'Direct',
  '官方套餐来源': 'Official plan source',
  // v1.0.10 设置页瘦身（4 组具象结构）+ 更新说明弹层（What's New）。
  '账号与功能': 'Account & features',
  '多账号登录、备注与切换': 'Sign in, rename, and switch between accounts',
  '定义、启停与模型覆盖（与桌面端同步）':
      'Create, toggle, and override models (synced with desktop)',
  '套餐剩余额度、历史趋势与用量统计': 'Plan quota, history trends, and usage stats',
  '通用': 'General',
  '外观与语言': 'Appearance & language',
  '深浅主题与界面语言': 'Theme appearance and app language',
  '对话与首页': 'Chat & home',
  '工具调用展示、代码高亮、提问自动采纳与首页多电脑任务':
      'Tool display, code highlight, auto-resolve, and other-computer tasks',
  '审批、任务完成等后台提醒开关与通知记录':
      'Approval and task completion alerts, plus notification ledger',
  '语音听写与自动整理指令配置': 'Speech dictation and automatic prompt polishing',
  '冷启动与后台切回验证（系统锁屏 / PIN）、防截屏':
      'Require unlock on launch/resume (system lock / PIN) and screen privacy',
  '未开启': 'Off',
  '软件更新、更新说明、清除缓存与开源许可':
      'Updates, release notes, clear cache, and open-source licenses',
  '首页': 'Home',
  '更新与说明': 'Updates & release notes',
  '本版更新说明': 'What’s new in this version',
  '更新说明': 'What’s new',
  '点击查看大图': 'Tap to zoom',
  '首页用量速览、已保存工作流一键启动与设置页精简':
      'Home usage quick view, one-tap saved workflows, and streamlined settings',
  '首页「用量速览」与多账号聚合':
      'Home Usage Quick View & multi-account aggregation',
  '首页顶栏新增用量速览，同屏查看官方 GLM Coding Plan、激活态 Start Plan 福利包（桌面离线也可直连查看）与多账号缓存；点右上角 + 可自定义排序、显隐，并按需添加外部套餐额度查询（支持 Kimi Coding、OpenCode Go、GLM Coding Plan 直连、小米 MiMo Token Plan、Ollama Cloud、Command Code，查询方式与开源工具 cc-switch 的实现同类；仅查剩余额度，订阅与模型配置请在桌面端完成）。':
      'Quickly view official GLM Coding Plan, active Start Plan bonus packs (direct even when desktop is offline), and multi-account cache from the home top bar. Tap + to reorder, toggle, or add external quota lookups (Kimi Coding, OpenCode Go, GLM Coding Plan direct, Xiaomi MiMo Token Plan, Ollama Cloud, Command Code — the same approach as the open-source cc-switch tool; quota tracking only; manage subscriptions on desktop).',
  '已保存工作流一键启动': 'One-tap saved workflows',
  '任务主页右上角菜单新增「已保存工作流」，按当前项目与全局分类浏览，支持无参一键运行或填写参数校验后直接启动。':
      'Open Saved workflows from the home menu to browse project and global workflows, launch directly, or fill validated arguments.',
  '模型「视觉」标签对齐桌面与工作流分组':
      'Desktop-aligned Vision badges & grouped workflow models',
  '四处模型选择弹层的「视觉」标签紧跟模型名称右侧并提亮深色对比度；工作流模型列表支持按提供方/套餐折叠分组。':
      'Vision badges now sit right next to model names with improved dark-mode contrast; workflow model pickers group by provider and plan.',
  '项目顺序默认跟随桌面端': 'Project order follows desktop by default',
  '主页项目默认同步桌面侧栏拖动顺序，仍保留本机拖动微调与「恢复跟随桌面」一键复位。':
      'Home projects follow your desktop sidebar order live, while keeping local drag reorder and a one-tap Reset to desktop order option.',
  '设置页结构精简': 'Streamlined Settings layout',
  '重组为「账号与功能 / 通用 / 安全 / 关于」四组清晰入口，外观与语言、更新开关收进二级页，一屏直达不杂乱。':
      'Reorganized into four clear sections (Account & features, General, Security, About), tucking appearance and update switches into subpages.',
  '小窗模式白屏修复': 'Small-window blank screen fixed',
  '部分机型把应用挂到系统小窗后整页空白、只剩悬浮按钮；现已修正被错误放大的顶部安全区，小窗内可正常使用。':
      'On some devices the app showed a blank page with only the floating button in the system small window; the oversized top safe area is now corrected, so the app works normally in small windows.',
  '账号与电脑连线图、福利中心与多电脑首页汇总':
      'Account–computer wiring, welfare center, and multi-computer home summary',
  '「账号与电脑」连线图': 'Account & computer wiring view',
  '设置里的账号管理页改为左账号、右电脑的关系图：蓝色表示当前激活，实线与虚线区分是否真的连通；电脑端换了账号会画出跨行改绑关系，点一下就能改绑并接上。':
      'The account management page is now a wiring view with accounts on the left and computers on the right: blue marks the active account/computer, solid vs dashed lines show whether the connection is real, and a computer that switched accounts shows a cross-row rebinding link—tap once to rebind and connect.',
  '福利中心与官方福利提醒': 'Welfare center and official welfare reminders',
  '设置新增「福利中心」，一屏查看本机全部账号的福利包余量与活动，逐账号确认领取（领取前需完成简单口算与官方安全验证）；通知设置可开启「官方福利提醒」，未领福利按冷却与夜间免打扰规则提醒，点通知直达福利中心。':
      'Settings now has a Welfare Center to view bonus-pack balances and campaigns for every signed-in account and claim account by account (with a quick arithmetic check and official verification). Enable Official welfare reminders in Notifications to be reminded under cooldown and quiet hours; tap a reminder to open the Welfare Center.',
  '同账号多电脑首页实时汇总': 'Live multi-computer home summary for one account',
  '开启「首页显示其他电脑任务」后，首页实时汇总当前账号下最多 3 台在线电脑的项目与任务，卡片与项目组标明所属电脑；新建任务时也能直接切换电脑。':
      'With Show tasks from other computers enabled, Home aggregates projects and tasks from up to 3 online computers of the current account in real time, with computer badges on cards and groups; you can also switch computers when creating a task.',
  '手机端直接领取官方福利': 'Claim official welfare directly on your phone',
  '首页的官方福利卡现在可以直接在手机上领取，完成官方安全验证后即刻到账，不必再跑到电脑端操作。':
      'Official welfare cards on Home can now be claimed directly on your phone—complete the official security check and the reward lands immediately, no need to switch to desktop.',
  '电脑端换账号后手机自动接续':
      'Phone reconnects automatically after desktop account switch',
  '电脑端退出并登录另一个账号后，手机不再一直停在「等待桌面端确认」：会识别这台电脑的新账号并给出「换账号重连」，点一下即接上；同一账号下换了设备身份则自动接上。':
      'After you sign out and sign in to another account on desktop, the phone no longer stays on “Waiting for desktop confirmation”: it detects the computer’s new account and offers Switch account & reconnect, one tap to reconnect; a new device identity under the same account reconnects automatically.',
  'iOS 版（实验性）、文件改动审查入口与子智能体模型三态':
      'Experimental iOS build, file-change review entry, and tri-state subagent models',
  'iOS 版（实验性）': 'iOS build (experimental)',
  'iOS 版首次以实验性形式提供：在 GitHub Releases 下载未签名 IPA，用自己的 Apple ID 签名后安装（免费签名每 7 天需重新签名）。前台使用与 Android 版一致，但 iOS 版后台不保持连接、没有应用内更新；安装步骤与限制见项目 README 的「iOS 版」一节。':
      'The iOS build is available for the first time as an experiment: download the unsigned IPA from GitHub Releases and install it after signing it with your own Apple ID (free signing must be renewed every 7 days). In the foreground it works just like the Android build, but on iOS the connection is not kept alive in the background and there are no in-app updates; see the “iOS” section of the project README for installation steps and limitations.',
  '会话页常驻「最新一轮文件改动」入口':
      'A persistent “Latest file changes” entry in conversations',
  '有文件变更的会话，输入框上方常驻一条紧凑的文件改动入口：点开即可查看本轮改了哪些文件与具体差异，多轮对话期间随时可查，长会话也不再因此跳回底部。需桌面端 4.1.2 及以上；更早的桌面端不显示该入口。':
      'Conversations with file changes now show a compact file-changes entry above the input box: tap it to see which files changed this round and the actual diffs. It is available at any point during a multi-turn conversation, and long conversations no longer jump back to the bottom because of it. Requires desktop 4.1.2 or later; older desktops do not show this entry.',
  '内置子智能体模型三态': 'Tri-state model choice for built-in subagents',
  '设置 →「子智能体」里，内置的 general-purpose 与 Explore 可选「默认（自动匹配）／跟随主模型／指定模型」，与桌面端保持同步，不再误清桌面端设定的跟随状态。「跟随主模型」需桌面端 4.1.2 及以上。':
      'In Settings → Subagents, the built-in general-purpose and Explore agents can now be set to Default (auto-match), Follow main model, or a specific model. The choice stays in sync with desktop, and a Follow main model setting made on desktop is no longer cleared by mistake. Follow main model requires desktop 4.1.2 or later.',
  '编辑重发可选同步回退文件改动':
      'Optionally revert file changes when editing and resending',
  '编辑历史提问并重发时，可按需勾选同步回退该轮之后 AI 修改的文件：默认保留文件，勾选后需二次确认。若服务端检测到外部修改而拦截回退，会说明原因，可直接改选「保留文件并重发」，或带着已输入的内容回到编辑框。桌面端 4.0.0 起支持。':
      'When you edit an earlier question and resend it, you can optionally revert the files the AI changed after that round: files are kept by default, and ticking the option asks for confirmation. If the server blocks the revert because of outside edits, it explains why, and you can either choose Keep files and resend or go back to the editor with your text intact. Supported on desktop 4.0.0 and later.',
  '并行工作流阶段进度与「停驻」状态':
      'Parallel workflow phase progress and the Parked state',
  '工作流运行详情页顶部新增并行阶段概览：当前阶段、已完成与失败数量、分阶段明细，随运行实时更新。子智能体列表与后台工作页可显示「停驻」状态，与持续运行清晰区分。停驻状态需桌面端 4.1.2 及以上。':
      'The workflow run detail page now opens with a parallel-phase overview: current phase, completed and failed counts, and a per-phase breakdown, all updating live as the run progresses. Subagent lists and the background work page can show a Parked state, clearly set apart from actively running. The Parked state requires desktop 4.1.2 or later.',
  '官方福利功能总开关（默认关闭）':
      'Master switch for official welfare features (off by default)',
  '设置 →「福利中心」新增「官方福利功能」总开关，默认关闭：未开启时首页不展示福利卡，也不会发起任何官方福利查询或领取请求；可随时按需开启。订阅用量查询不受影响。':
      'Settings → Welfare Center has a new Official welfare features master switch, off by default: while it is off, Home shows no welfare cards and no official welfare lookup or claim requests are sent. Turn it on whenever you like; subscription usage queries are unaffected.',
  '修复与细节': 'Fixes and polish',
  '只带附件不输文字也能直接发送（输入栏右侧自动切换为发送按钮）；子智能体列表翻页与刷新不再丢条目，管理页修复误显示开关、菜单缺失与整页转圈；修复特定时序下会话状态回退、带附件新建任务失败后没有去留提示，以及英文界面的若干细节。':
      'You can now send an attachment with no text (the right side of the input bar switches to Send automatically). Paging and refreshing the subagent list no longer drops entries, and the management page no longer shows stray switches, missing menus, or a full-page spinner. Also fixed a conversation state rollback in certain timings, a missing follow-up prompt when creating a task with an attachment fails, and several English UI details.',
  '完整输入侧状态区、PDF 与文本预览、桌面 4.2.0 适配':
      'Full composer status area, PDF and text previews, and desktop 4.2.0 support',
  '完整输入侧状态区': 'Full composer status area',
  'Goal、Todo、Activity、文件改动与上下文合并为同一行胶囊：目标可暂停/恢复，计划与活动可下钻，上下文保留详情与压缩入口。权限模式移到输入框 + 号旁，以图标和角标展示；窄屏可横滑，不再堆长进度条和整行文件卡。':
      'Goal, Todo, Activity, file changes, and context now share one row of capsules: pause or resume goals, drill into plans and activities, and keep context details and compaction one tap away. Permission mode moves next to the + button as an icon with badges. The row scrolls on narrow screens instead of stacking a long progress bar and a full-width file card.',
  '普通对话 Agent PDF 预览': 'Agent PDF preview in normal chats',
  'Agent 在普通回复中生成或引用 PDF 时，正文文件名和下方文件卡都可直接点开预览，不再显示原始引用标记。支持相对路径、~/、中文与空格；文件缺失、变化、超限或损坏都有明确提示。预览页右上角可一键保存到手机。':
      'When an agent creates or references a PDF in a normal reply, both the filename in the message and the card below open the preview directly—no raw citation markers. Relative paths, ~/, Chinese names, and spaces are supported, with clear errors for missing, changed, oversized, or damaged files. Save the file to your phone from the top-right of the preview page.',
  '文本与 PDF 附件预览': 'Text and PDF attachment preview',
  'Markdown、JSON、代码、日志等文本附件可滚动阅读、选择复制和分享；PDF 附件在应用内逐页预览、缩放、翻页和分享，两个预览页都带保存按钮。文本超过 512KiB、PDF 超过 16MB 时转入保存到手机，可用系统应用打开。':
      'Markdown, JSON, code, logs, and other text attachments can be scrolled, selected, copied, and shared. PDF attachments open in the app with page turning, zoom, and sharing, and both preview pages have a save button. Text over 512KiB and PDFs over 16MB switch to save-to-phone so you can open them with a system app.',
  '加油包与额度提醒（桌面 4.2.0）': 'Credit packs and quota alerts (desktop 4.2.0)',
  '用量页与速览显示加油包余量、包数和到期时间；会话页区分额度偏低、耗尽与自动使用加油包。额度名称统一为官方口径，补团队套餐卡与 Start Plan 今日余额；百分比保留一位小数，重置时间显示到几点几分。':
      'Usage and the quick sheet show credit-pack balance, count, and expiry. Conversations distinguish low quota, exhaustion, and automatic credit-pack use. Quota labels now match the official wording, with team-plan cards and Start Plan daily balance; percentages keep one decimal and reset times include hours and minutes.',
  '工作区与账号连接修复': 'Workspace and account connection fixes',
  '桌面标签页开着但未激活时，手机改为带项目意图让桌面现场打开，不再反复重发并重新加载；无法自动打开时降慢档重试并说明原因。切当前账号、电脑未开、无可接电脑与电脑端已换账号等场景都有明确反馈。':
      'When a desktop tab is open but inactive, the phone now asks the desktop to open that project instead of repeatedly retrying and reloading. If it cannot be opened automatically, retries slow down and explain why. Switching accounts, an offline computer, no available computer, or a different desktop account now all have clear feedback.',
  '桌面 4.2.0 适配': 'Desktop 4.2.0 support',
  '单次消息附件上限提高到 10 个；编辑重发不再误触发压缩或改错 Goal；子智能体非法名称就地提示，与内置名称重名时保存前拦截，不再只显示英文错误。':
      'Up to 10 attachments per message; editing and resending no longer triggers compaction or changes the wrong Goal; invalid subagent names are flagged inline, and built-in name collisions are blocked before saving instead of returning only an English error.',
  '重置额度修复请求编号、超时核对、防连点与申领冷却；额度缺值、团队账号缓存、多账号首载与 Start Plan 显示问题一并修复。Agent PDF 还处理了畸形引用、中文 %20 路径、旧桌面边界与校验等待期闪烁。':
      'Quota reset now uses correct request IDs, verifies timeouts, blocks double taps, and cools down claims. Also fixed missing quota values, team-account caching, multi-account first load, and Start Plan display. Agent PDF handles malformed citations, Chinese %20 paths, legacy desktop limits, and flicker during validation.',
  '读取官方订阅额度失败，可点右上角重试':
      'Failed to load official quota. Tap refresh above to retry.',
  '当前账号暂无官方套餐额度数据': 'No official coding plan quota for this account',
  '每周配额': 'Weekly quota',
  'MCP 额度': 'MCP quota',
  '今日累计': 'Today total',
  '今日峰值': 'Today peak',
  '外部订阅': 'External',
  '外部额度': 'External',
  '正在查询外部订阅额度…': 'Fetching external subscription quotas…',
  '正在查询外部额度…': 'Fetching external quotas…',
  '外部额度查询（可选）': 'External quota lookups (optional)',
  '仅查剩余额度，订阅与模型配置请在桌面端完成':
      'Quota tracking only; manage subscriptions and models on desktop',
  '添加外部额度查询': 'Add external quota lookup',
  '最多可添加 20 个外部额度查询': 'Up to 20 external quota lookups allowed',
  '正在获取模型目录…': 'Loading model catalog…',
  '闲时': 'Off-peak',
  '高速': 'Fast',
  '速': 'Fast',
  '卡': 'Card',
  '包': 'Plan',
  '包月': 'Monthly',
  '试用': 'Trial',
  '专业': 'Pro',
  '超大': 'Max',
  '轻量': 'Lite',
  '配置 Kimi / OpenCode Go 等外部订阅额度':
      'Configure Kimi / OpenCode Go external quotas',
  '查看完整用量统计': 'View full usage stats',
  '外部订阅额度配置': 'External subscription quotas',
  'API Key 仅加密保存在本机，手机直连对应官方 HTTPS 接口查询，留空即关闭该项。':
      'API keys are encrypted on-device and sent only to the provider’s HTTPS endpoint. Leave blank to disable.',
  '留空不启用': 'Leave blank to disable',
  '接口地址（可选）': 'Base URL (optional)',
  '7 天额度': '7-day quota',
  '5 小时滚动': '5-hour rolling',
  '每周额度': 'Weekly quota',
  '每月额度': 'Monthly quota',
  '接口地址无效（仅支持 HTTPS 地址）': 'Invalid endpoint URL (HTTPS only)',
  'API Key 失效或未授权（401）': 'API key invalid or unauthorized (401)',
  '请求被拒绝（403），可能被风控拦截或 Key 无权限':
      'Request forbidden (403) — blocked or insufficient permissions',
  '用量接口不存在（404），请检查接口地址':
      'Usage endpoint not found (404) — check base URL',
  '请求超时，请检查网络后重试': 'Request timed out. Check your network and retry.',
  '返回数据格式无法识别': 'Unrecognized response format',
  '网络连接失败，请稍后重试': 'Network connection failed. Try again later.',
  '查询失败，请稍后重试': 'Query failed. Try again later.',
  '查询失败': 'Query failed',
  '请确认使用的是 Kimi Coding API Key（kimi.com/code/console）':
      'Verify your Kimi Coding API key (kimi.com/code/console)',
  '请确认使用的是 OpenCode Go API Key（opencode.ai/auth）':
      'Verify your OpenCode Go API key (opencode.ai/auth)',
  'GLM Coding Plan 直连': 'GLM Coding Plan (direct)',
  '小米 MiMo Token Plan': 'Xiaomi MiMo Token Plan',
  '本期额度': 'Current-period credits',
  '请确认使用的是智谱 GLM Coding Plan API Key（国际版账号请把接口地址改为 https://api.z.ai）':
      'Verify your Zhipu GLM Coding Plan API key (international accounts: change the base URL to https://api.z.ai)',
  '请确认使用的是小米 MiMo Token Plan API Key（tp- 开头；sk- 开头是按量付费 Key）':
      'Verify your Xiaomi MiMo Token Plan API key (starts with tp-; sk- keys are pay-as-you-go)',
  '请确认使用的是 Ollama Cloud API Key（ollama.com/settings/keys）':
      'Verify your Ollama Cloud API key (ollama.com/settings/keys)',
  '请确认使用的是 Command Code API Key（该接口为官方命令行工具的私有路由，可能变动）':
      'Verify your Command Code API key (this endpoint is the official CLI’s private route and may change)',
  '• 查询方式与开源工具 cc-switch 的实现同类：直连各家官方额度接口，只读取额度数据。':
      '• Queries work the same way as the open-source cc-switch tool: direct calls to each provider’s official quota endpoint, reading quota data only.',
  '加密存储写入失败，请重试': 'Failed to save to secure storage. Please retry.',
  'API Key 格式无效（含换行或非法字符）':
      'Invalid API key format (contains newline or illegal characters)',
  '桌面端未登录官方账号，无法读取套餐额度':
      'Desktop is not signed in to an official account',
  '官方额度服务暂时不可用，请稍后刷新':
      'Official quota service is temporarily unavailable; try refreshing later',
  '正在启动工作流，请稍候': 'Starting workflow, please wait',
  '部分工作流列表加载失败，下拉可重试':
      'Part of the workflow list failed to load; pull down to retry',
  '自定义与添加额度': 'Customize & add quotas',
  '自定义用量速览': 'Customize Quota Quick View',
  '显示与顺序': 'Display & order',
  '拖动左侧手柄调整顺序，开关控制是否展示':
      'Drag the handle to reorder; toggle switches to show or hide',
  '拖动左侧手柄调整顺序': 'Drag to reorder',
  '有福利包时自动显示': 'Shown automatically when active',
  '官方套餐': 'Official plan',
  '自动': 'Auto',
  '来源': 'Source',
  '外部订阅账号（可选）': 'External subscriptions (optional)',
  '添加外部订阅账号': 'Add external subscription',
  '安全说明 · 直连官网，开源可审':
      'Security · Direct to official API, open-source',
  '• 仅手机直连对应官网 HTTPS 接口（禁止重定向），不经中继服务器，也不记录日志。':
      '• Connects directly from your phone over HTTPS (redirects disabled); never passes through relay servers or logs keys.',
  '• API Key 加密存于系统钥匙串且关闭云备份；输入框已禁用键盘联想；建议优先使用可随时吊销的专用 Key。':
      '• Stored encrypted in device keychain with cloud backup off; keyboard suggestions disabled; prefer a dedicated revocable key.',
  '• 查询代码完全开源在 external_quota.dart，可自行或交给 AI 核对。':
      '• Full query logic is open-source in external_quota.dart so you (or your AI) can audit it anytime.',
  '复制源码链接': 'Copy source URL',
  '已复制源码链接': 'Source URL copied',
  '粘贴对应平台 API Key': 'Paste provider API key',
  '已隐藏全部额度卡片，可点右上角 + 自定义':
      'All quota cards are hidden. Tap + in the top right to customize.',
  '当前未启用官方套餐，可点右上角 + 自定义显示':
      'No active official plan found. Tap + in the top right to customize.',
  '仅含本次运行内存日志，已自动脱敏':
      'In-memory logs from this run only; automatically redacted',
  '导出诊断日志': 'Export diagnostic logs',
  '导出': 'Export',
  '将导出本次运行的内存日志（已自动脱敏，移除令牌、密钥、路径用户名与设备 ID 等敏感信息）。':
      'Export in-memory logs from this session. Sensitive fields such as tokens, keys, path usernames, and device IDs are automatically redacted.',
  '已生成脱敏诊断日志': 'Redacted diagnostic log generated',
  '当前暂无运行日志，已导出基础信息':
      'No runtime logs yet; exported basic metadata',
  '正在读取图片…': 'Loading image…',
  '图片超过 16 MB，无法直接预览': 'Image exceeds 16 MB and cannot be previewed directly',
  '可保存到手机用系统相册查看': 'Save it to your phone to view in the gallery app',
  '文件不是有效的图片或已损坏': 'File is not a valid image or is corrupted',
  '可保存到手机用其他应用检查或打开': 'Save it to your phone to inspect or open with another app',
  '图片解码失败': 'Failed to decode image',
  '该图片格式不受支持或数据损坏，可保存到手机查看':
      'This image format is unsupported or corrupted. Save it to your phone to view.',
  '图片文件为空': 'Image file is empty',
  '无法在应用内预览空文件': 'Cannot preview an empty file in the app',
  '图片读取失败': 'Failed to load image',
  '请稍后重试或保存到手机查看': 'Please retry later or save it to your phone',
  '收到分享内容': 'Shared content received',
  '选择将分享的文本或文件填入当前会话，或回到首页选择其他会话。不会自动发送。':
      'Insert the shared text or files into the current session, or return home to choose another session. Nothing will be sent automatically.',
  '选择其他会话': 'Choose another session',
  '填入当前会话': 'Insert into current session',
  '已填入分享内容，跳过 {n} 个超限或超数量文件':
      'Shared content inserted; skipped {n} oversized or excess file(s)',
  '已填入分享内容，确认后再发送': 'Shared content inserted; review before sending',
  '已选择 {n} 个文件': '{n} file(s) selected',
  '选择要填入的会话': 'Choose a session to insert into',
  '将分享内容填入新建任务的草稿': 'Insert shared content into a new task draft',
  '会话': 'Session',
  // 账号↔电脑连线图重构（account-wiring-6）
  '后台在线': 'Background online',
  '在线 · 点按连接': 'Online · tap to connect',
  '电脑端已登录「': 'Desktop signed in as "',
  '暂无电脑': 'No computers',
  '暂无已添加电脑': 'No paired computers yet',
  '更多操作': 'More actions',
  '切换到这台电脑': 'Switch to this computer',
  '查看该账号在线设备': 'View online computers for this account',
  '扫码 / 链接添加电脑': 'Scan / paste link to add computer',
  '切换当前账号失败，请重试': 'Could not switch account. Please try again.',
  '设为当前并连接「': 'Set current & connect to "',
  '已切换到「': 'Switched to "',
  '」，正在连接…': '", connecting…',
  '设备清单没取到，未切换账号':
      "Couldn't load devices. Account not switched.",
  '该账号下暂无可连接的电脑，请先添加':
      'No computer to connect under this account yet. Add one first.',
  '该账号下的电脑凭据已失效，请重新扫码':
      "This account's computer credentials have expired — please rescan",
  '已切换当前账号，电脑上线后会自动连接':
      "Account switched. It'll connect automatically once the computer is online.",
  '当前没有已连接的电脑，请重新连接后重试':
      'No computer is connected. Reconnect, then try again.',
  '当前未连接电脑，操作未执行': 'No computer is connected. No action was taken.',
  '，切回后再设为当前': ', switch it back, then try again.',
  '」「': '" / "',
  '额度获取失败，稍后自动重试': 'Could not load plan usage. Retrying automatically later.',
  '当前账号未加入团队套餐（可切回个人套餐查看）。':
      'This account is not on a Team Plan (switch to Individual Plan to view).',
  '当前已在线': 'Currently online',
  '正在连接「': 'Connecting to "',
  '正在重新连接「': 'Reconnecting to "',
  '」…': '"…',
  '连接失败：': 'Connection failed: ',
  '当前已连通': 'Current · online',
  '当前未连通': 'Current · not connected',
  '非当前已连通': 'Other · online',
  '非当前未连通': 'Other · not connected',
  '从该账号在线设备选择': 'Choose from online computers on this account',
  '当前电脑': 'Current computer',
  '当前首页仅展示「': 'Home currently shows only "',
  '」任务；如需同时查看其他电脑任务，可前往开启「首页显示其他电脑任务」':
      '" tasks. Enable "Show other computers\' tasks on home" to view others.',
  '当前首页实时展示「': 'Home live-shows "',
  '」，底部同时展示其他电脑的缓存任务（点击调整）':
      '", with other computers\' cached tasks below (tap to adjust).',
  '点账号管理账号，点电脑切换或连接。':
      'Tap an account to manage it, or tap a computer to switch or connect.',
  // welfare-center-and-notify：福利中心、口算防脚本确认与福利通知
  '福利中心': 'Welfare Center',
  '查看各账号福利活动、领取状态与福利包余量':
      'View rewards, claim status, and package balances for each account',
  '官方福利提醒': 'Official reward notifications',
  '检测到已登录账号有未领官方福利时推送提醒（冷却防打扰，最多 3 次），点按直达福利中心':
      'Notify when any signed-in account has an unclaimed official reward (with cooldown, up to 3 times); tap to open Welfare Center',
  '直连官方服务查询各账号福利包余量与活动状态；每账号需分别确认与口算验证后领取。':
      'Connects directly to the official service for package balances and reward campaigns; each account is confirmed and verified separately.',
  '暂无已登录账号': 'No signed-in accounts',
  '请先登录 ZCode 账号，再查看各账号福利活动与福利包余量。':
      'Sign in to a ZCode account first to check rewards and package balances.',
  '去登录账号': 'Sign in',
  '福利包与 Start Plan 余量': 'Reward packs & Start Plan balance',
  '正在读取余量…': 'Loading balance…',
  '凭据已失效，无法读取余量': 'Credentials expired; cannot read balance',
  '暂无法读取余量': 'Balance temporarily unavailable',
  '当前暂无生效中的 Start Plan / 福利包': 'No active Start Plan or reward pack',
  '正在检查福利活动…': 'Checking reward campaigns…',
  '已领取': 'Claimed',
  '当前暂无可领福利': 'No claimable rewards right now',
  '检查失败，请检查网络后重试': 'Check failed; check network and retry',
  '凭据失效，请重新登录': 'Credentials expired; please sign in again',
  '去重新登录': 'Sign in again',
  '待领取：': 'Available: ',
  '待领取：官方福利': 'Available: Official reward',
  '已忽略通知提醒（仍可在此手动领取）':
      'Notification dismissed (you can still claim manually here)',
  '忽略本次活动': 'Dismiss',
  '已忽略本次活动提醒': 'Notification dismissed for this campaign',
  '已触发限流或风控提示，请前往电脑端 ZCode 客户端完成领取。':
      'Rate-limit or risk control triggered; please claim on the ZCode desktop app.',
  '请求过于频繁，请停手稍后或前往电脑端领取':
      'Too many requests. Wait or claim on the ZCode desktop app.',
  '请求过于频繁，请停手稍后或前往电脑端领取。':
      'Too many requests. Wait or claim on the ZCode desktop app.',
  '请求过于频繁，建议稍后或前往电脑端 ZCode 客户端领取。':
      'Too many requests. Try later or claim on the ZCode desktop app.',
  '领取被拒绝，建议前往电脑端领取。':
      'Claim rejected; please claim on the ZCode desktop app.',
  '安全验证超时，请重新验证后再领取。':
      'Security verification timed out. Verify again before claiming.',
  '确认领取官方福利': 'Confirm reward claim',
  '请先完成下方简单口算以确认本人操作，随后将进入官方安全验证。':
      'Solve the quick arithmetic below to confirm, then proceed to official security verification.',
  '换一题': 'New question',
  '计算结果': 'Answer',
  '输入整数答案': 'Enter integer answer',
  '答案不正确，请重新计算或换一题':
      'Incorrect answer. Try again or pick a new question',
  '确认领取': 'Confirm claim',
  '有可领取的官方福利，点按前往福利中心':
      'Official reward available; tap to open Welfare Center',
  '点按前往福利中心逐账号查看与领取':
      'Tap to open Welfare Center and claim account by account',
  '系统通知权限未开启，官方福利提醒可能无法展示；请在系统设置中允许通知':
      'Notification permission is off. Reward alerts may not appear; allow notifications in system settings',
  // home-live-multi-computer：同账号多电脑实时汇总
  '汇总中': 'Live',
  '首页实时汇总中': 'Aggregated live on home',
  '多选暂仅支持当前活跃电脑，请先切换电脑':
      'Multi-select only supports the active computer right now. Switch computers first',
  '切换目标电脑未完成，请重试':
      'Failed to switch to the target computer. Please try again',
  '找不到目标电脑档案': 'Target computer profile not found',
  '未能切换到目标电脑': 'Could not switch to the target computer',
  '实时汇总本账号下在线电脑（最多 3 台，离线电脑零轮询仅在已缓存时展示），退后台自动按策略省电断连':
      'Live-sync online computers on this account (up to 3; zero polling on offline computers, shown only when cached), with automatic power-saving disconnect in background',
  '当前首页实时汇总本账号下在线电脑（含「':
      'Home currently live-aggregates online computers on this account (including "',
  '」，最多 3 台），离线电脑仅在已缓存时展示（点击调整）':
      '", up to 3); offline computers show cached snapshots only (tap to adjust).',
  // 离线附件拦截与福利功能总开关
  '当前未连接电脑，暂无法上传附件':
      'Not connected to a computer; cannot upload attachments right now',
  '当前未连接电脑，暂无法发送附件':
      'Not connected to a computer; cannot send attachments right now',
  '附件上传超时': 'Attachment upload timed out',
  '附件上传已中断': 'Attachment upload interrupted',
  '上传失败 点此重试': 'Upload failed · tap to retry',
  '发送失败：': 'Failed to send: ',
  '编辑失败：': 'Edit failed: ',
  '已开启': 'On',
  '官方福利功能': 'Official welfare features',
  '默认关闭。开启后将恢复首页福利卡、活动查询、手动领取与福利提醒':
      'Off by default. Turn on to enable the home reward card, campaign checks, manual claiming, and reward notifications',
  '关闭后将立即停用首页福利卡、活动查询、手动领取并清理福利提醒':
      'Turn off to immediately disable the home reward card, campaign checks, manual claiming, and clear reward notifications',
  '官方福利功能已关闭': 'Official welfare features are off',
  '关闭期间不会发起官方福利活动查询、首页福利卡展示、手动领取或福利提醒通知。基础订阅用量与已生效福利包余量仍可在「订阅用量」和首页「用量速览」中正常查看。':
      'While off, no official reward campaign checks, home reward cards, manual claims, or reward notifications will run. Subscription usage and active package balances remain available in Usage and Quick Usage.',
  '请先在「设置 → 福利中心」开启官方福利功能后生效':
      'Turn on official welfare features in Settings → Welfare Center first',
  // 内置子智能体三态
  '默认（自动匹配）': 'Default (auto-match)',
  '跟随主模型': 'Follow main model',
  '思考档': 'Thinking',
  '继承': 'Inherit',
  '编程套餐的 GLM-5.4 / GLM-5.3 会话用 GLM-5.3-Flash，其余跟随主模型':
      'Uses GLM-5.3-Flash for Coding Plan GLM-5.4 / GLM-5.3 sessions; follows main model otherwise',
  '始终使用当前会话的主模型': "Always use the current session's main model",
  // 后台子智能体与后台工作停驻态（覆盖官方词表小写 parked）
  '停驻': 'Parked',
  // 编辑重发可选保留或回退文件改动
  '编辑并重发': 'Edit & resend',
  '同时回退此轮之后的文件改动': 'Also revert file changes after this turn',
  '默认关闭（仅重置对话并保留当前文件）':
      'Off by default (reset conversation only and keep current files)',
  '已开启：确认后将同时还原此轮之后由 AI 修改的文件':
      'Enabled: after confirmation, AI-edited files after this turn will also be restored',
  '会话状态已变化，无法回退文件改动':
      'Conversation state changed; cannot revert file changes',
  '确认同时回退文件改动？': 'Confirm reverting file changes?',
  '除丢弃此轮之后的对话回复外，还会把此轮之后由 AI 修改的文件恢复到本轮开始前。如检测到外部修改或被忽略的文件，本次不会写入任何文件且对话不会被裁剪。':
      'In addition to discarding replies after this turn, files edited by AI after this turn will be restored to before this turn. If external modifications or ignored files are detected, no files will be written and the conversation will remain unchanged.',
  '确认回退并重发': 'Revert and resend',
  '文件无法安全回退': 'Cannot safely revert files',
  '部分文件已被外部修改或无法安全还原，未写入任何文件，对话也尚未裁剪。':
      'Some files were modified externally or cannot be safely restored. No files were written and the conversation was not truncated.',
  '部分文件改动属于已忽略范围（如命令行直接修改），无法自动回退，未写入任何文件，对话也尚未裁剪。':
      'Some file changes are in ignored scope (such as direct shell edits) and cannot be reverted automatically. No files were written and the conversation was not truncated.',
  '当前没有可安全回退的文件改动，对话尚未裁剪。':
      'No file changes can be safely reverted right now. The conversation was not truncated.',
  '回退过程中检测到文件状态冲突，未修改对话。':
      'A file state conflict was detected while reverting. The conversation was not modified.',
  '无法安全回退文件改动，对话尚未裁剪。':
      'Could not safely revert file changes. The conversation was not truncated.',
  '不能安全回退': 'Unsafe to revert',
  '已忽略': 'Ignored',
  '可安全回退': 'Safe to revert',
  '保留文件并重发': 'Keep files & resend',
  // 最新一轮文件改动常驻审查入口
  '最新一轮文件改动': 'Latest file changes',
  '当前暂无最新文件改动': 'No latest file changes',
  '独立修改片段': 'Separate edits',
  '包含独立修改片段，此处仅反映本轮变动而非完整工作区状态':
      'Contains separate non-contiguous edits; reflects only this turn rather than full workspace state',
  '独立修改片段 · 仅反映本轮变动，非完整工作区状态':
      'Separate edits · reflects only this turn, not full workspace state',
  // 并行工作流阶段计数与失败汇总
  '并行阶段概览': 'Parallel stage overview',
  '当前阶段': 'Current phase',
  '当前阶段：': 'Current phase: ',
  '执行体': 'Actors',
  '节点': 'Nodes',
  '未列出节点': 'Unlisted nodes',
  '未命名阶段': 'Unnamed phase',
  // 删除子智能体确认框正文（英文模式此前漏翻）
  // 子智能体列表弹层：后台刷新失败时保留已加载结果的行内提示
  '刷新失败，显示的是之前加载的结果':
    'Refresh failed — showing previously loaded results',
  // 旧桌面不支持内置子智能体「跟随主模型」
  '当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）':
    'This desktop version does not support "Follow main model" (requires ZCode 4.1.2 or later)',
  // 回退文件改动的编辑重发超时：结果可能已生效
  '结果未知：无法确认编辑是否已生效，请核对会话与文件':
    'Result unknown: could not confirm whether the edit took effect — please check the conversation and files',
  // 带附件的新建发送在建出任务后失败/取消：空任务仍在
  '新任务已创建，可重试或删除': 'The new task was created — retry or delete it',
  // 子智能体编辑器的名称规则（三条文案取官方桌面 4.2.0 原文）
  '只能用英文字母、数字和连字符（-），3–50 个字符':
    'English letters, digits, and hyphens (-) only, 3–50 characters',
  '不支持中文、空格、下划线等字符，只能用英文字母、数字和连字符（-）':
    'Only English letters, digits, and hyphens (-) are allowed; no spaces, underscores, or other characters',
  '长度必须在 3 到 50 个字符之间': 'Length must be between 3 and 50',
  // 会话附件预览（文本类与 PDF，对齐桌面端 4.2.0 的预览范围）
  '该附件类型不支持预览（仅图片、文本与 PDF）':
    'Preview is not supported for this attachment type (images, text, and PDF only)',
  '视频与 Office 文件暂不支持预览，可在电脑端查看':
    'Video and Office files cannot be previewed here. View them on your computer.',
  '文本附件超过 512KiB，暂不支持应用内预览，可在电脑端查看':
    'Text attachments over 512 KiB cannot be previewed here. View on your computer.',
  'PDF 超过 16MB，暂不支持应用内预览，可在电脑端查看':
    'PDFs over 16 MB cannot be previewed here. View on your computer.',
  '当前设备暂不支持应用内 PDF 预览，可在电脑端查看':
    'In-app PDF preview is not available on this device. View on your computer.',
  '当前电脑端不支持预览此附件，请在电脑端查看':
    'This desktop version cannot preview this attachment. View it on your computer.',
  '附件读取失败：': 'Could not read attachment: ',
  '最多 10 个附件': 'Up to 10 attachments',
  '附件超过 10 个，请先移除多余附件':
    'More than 10 attachments. Remove the extra ones first.',
  // 加油包与会话个人套餐横幅（官方桌面 4.2.0 原文对位）
  '加油包': 'Credits packs',
  '购买加油包请到电脑端 ZCode': 'Buy credits packs in ZCode on your computer',
  '套餐额度已耗尽。': 'Plan quota exhausted.',
  '套餐额度已耗尽，可加购、升级或等待重置。':
    'Plan quota exhausted. Add credits, upgrade, or wait for a reset.',
  '套餐额度已耗尽，自动使用加油包，优先使用即将到期的。':
    'Plan quota exhausted. Packs are used automatically, earliest expiry first.',
  // 编辑重发的 Goal 命令阻断（官方桌面 4.2.0 原文对位）
  '请在 /goal 后输入目标内容。': 'Enter a goal after /goal.',
  '此处不支持该 Goal 命令，请使用 /goal <目标> 或 /goal resume。':
    'This Goal command is not supported here. Use /goal <objective> or /goal resume.',
  'Goal 无法在 Plan 模式下使用，请切换模式。':
    'Goal is unavailable in Plan mode. Switch modes to continue.',
};

final _customPatterns = <_L10nPattern>[
  // 修订链血缘行（中文前缀+动态 runId 拼接串；详情页 Text 走 tr→此
  // 模式命中）。官方 en-US.ts:7289-7290 对位。
  _L10nPattern(RegExp(r'^已被替代，后继 run ([\s\S]+)$'), 'Superseded by run {id}', {
    'id': 1,
  }),
  _L10nPattern(RegExp(r'^调整自 run ([\s\S]+)$'), 'Amends run {id}', {'id': 1}),
  _L10nPattern(RegExp(r'^本次无法删除：([\s\S]+)$'), 'Cannot delete now: {reason}', {
    'reason': 1,
  }),
  _L10nPattern(RegExp(r'^发送失败：([\s\S]+)$'), 'Failed to send: {detail}', {
    'detail': 1,
  }),
  _L10nPattern(RegExp(r'^· 分支会话「([\s\S]+)」$'), '· Forked session “{t}”', {
    't': 1,
  }),
  _L10nPattern(
    RegExp(r'^· 产物 ([\s\S]+)（被其他会话引用）$'),
    '· Artifact {n} (referenced by another session)',
    {'n': 1},
  ),
  // 其他电脑聚合区。
  _L10nPattern(RegExp(r'^其他电脑（(\d+)）$'), 'Other computers ({count})', {
    'count': 1,
  }),
  _L10nPattern(RegExp(r'^缓存于 ([\s\S]+)$'), 'Cached {time}', {'time': 1}),

  // 早前批次：领取成功 snackbar（权益名顿号拼接）。
  _L10nPattern(RegExp(r'^已领取：([\s\S]+)$'), 'Claimed: {names}', {'names': 1}),
  // 个人套餐额度横幅：百分比插入位置与官方一致。
  _L10nPattern(
    RegExp(r'^套餐额度剩余 (\d+)%.$'),
    'Plan quota: {percent}% left.',
    {'percent': 1},
  ),
  _L10nPattern(
    RegExp(r'^套餐额度剩余 (\d+)%，耗尽后自动使用加油包。$'),
    'Plan quota: {percent}% left. Packs are used automatically when exhausted.',
    {'percent': 1},
  ),
  _L10nPattern(
    RegExp(r'^剩余 ([\d.]+)% · (\d+) 包$'),
    '{percent}% left · {count} packs',
    {'percent': 1, 'count': 2},
  ),
  _L10nPattern(RegExp(r'^(\d+) 包$'), '{count} packs', {'count': 1}),
  _L10nPattern(
    RegExp(r'^最近到期 ([\s\S]+)$'),
    'Earliest expiry: {time}',
    {'time': 1},
  ),
  // 子智能体编辑器：保留名提示（带上用户输入的名字）。
  _L10nPattern(
    RegExp(r'^名称「([\s\S]+)」是内置子智能体的名称，请换一个$'),
    '"{name}" is a built-in subagent name. Choose a different name.',
    {'name': 1},
  ),

  // 账号管理副标题（拼接串，count=1 单数）。
  _L10nPattern(
    RegExp(r'^([\s\S]+) · 1 台电脑 · 连接中$'),
    '{account} · 1 computer · Connected',
    {'account': 1},
  ),
  _L10nPattern(
    RegExp(r'^([\s\S]+) · (\d+) 台电脑 · 连接中$'),
    '{account} · {count} computers · Connected',
    {'account': 1, 'count': 2},
  ),
  _L10nPattern(RegExp(r'^([\s\S]+) · 1 台电脑$'), '{account} · 1 computer', {
    'account': 1,
  }),
  _L10nPattern(
    RegExp(r'^([\s\S]+) · (\d+) 台电脑$'),
    '{account} · {count} computers',
    {'account': 1, 'count': 2},
  ),

  // 设备列表「以 {账号} 拉取」chip。
  _L10nPattern(RegExp(r'^以 ([\s\S]+) 拉取$'), 'Fetch with {account}', {
    'account': 1,
  }),

  // 插值成串的泄漏——tr() 只做精确匹配+regex，带
  // 数值/变量的文案必须走 pattern（此前成组泄漏的根因）。
  // 修复+优化批参数串。
  _L10nPattern(RegExp(r'^归档选中的 (\d+) 个任务？$'), 'Archive {n} selected tasks?', {
    'n': 1,
  }),
  _L10nPattern(
    RegExp(r'^将选中的 (\d+) 个任务标为已读？$'),
    'Mark {n} selected tasks as read?',
    {'n': 1},
  ),
  _L10nPattern(RegExp(r'^显示全部 (\d+) 行$'), 'Show all {n} lines', {'n': 1}),
  _L10nPattern(RegExp(r'^事件（最新 (\d+) 条）$'), 'Events (latest {n})', {'n': 1}),
  _L10nPattern(RegExp(r'^产物（(\d+)）$'), 'Artifacts ({n})', {'n': 1}),
  _L10nPattern(
    RegExp(r'^已加入闲时队列（第 (\d+) 位）$'),
    'Queued for off-peak execution (#{pos})',
    {'pos': 1},
  ),
  _L10nPattern(
    RegExp(r'^第 (\d+) 次迭代 · ([\s\S]+)$'),
    'Iteration {n} · {status}',
    {'n': 1, 'status': 2},
  ),
  _L10nPattern(
    RegExp(r'^压缩发起失败：([\s\S]+)$'),
    'Failed to start compaction: {detail}',
    {'detail': 1},
  ),
  _L10nPattern(
    RegExp(r'^排队操作失败：([\s\S]+)$'),
    'Queue operation failed: {detail}',
    {'detail': 1},
  ),
  _L10nPattern(
    RegExp(r'^读取产物失败：([\s\S]+)$'),
    'Failed to read artifact: {detail}',
    {'detail': 1},
  ),
  _L10nPattern(RegExp(r'^读取失败：([\s\S]+)$'), 'Failed to load: {detail}', {
    'detail': 1,
  }),
  _L10nPattern(
    RegExp(r'^网页组件不可用：([\s\S]+)$'),
    'Web view unavailable: {detail}',
    {'detail': 1},
  ),
  _L10nPattern(RegExp(r'^渲染失败：([\s\S]+)$'), 'Failed to render: {detail}', {
    'detail': 1,
  }),
  _L10nPattern(RegExp(r'^压缩发起失败：([\s\S]+)$'), 'Failed to start compaction: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^排队操作失败：([\s\S]+)$'), 'Queue operation failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^读取产物失败：([\s\S]+)$'), 'Failed to read artifact: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^读取失败：([\s\S]+)$'), 'Failed to load: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^网页组件不可用：([\s\S]+)$'), 'Web view unavailable: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^渲染失败：([\s\S]+)$'), 'Failed to render: {detail}', {'detail': 1}),
  // l10n 补全批（2026-11-13）：错误恢复/反馈类插值串 pattern。
  _L10nPattern(RegExp(r'^信任失败：([\s\S]+)$'), 'Trust failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^切换失败，请重试：([\s\S]+)$'), 'Switch failed. Try again: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^创建失败，请重试：([\s\S]+)$'), 'Create failed. Try again: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^创建失败：([\s\S]+)$'), 'Create failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^删除失败：([\s\S]+)$'), 'Delete failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^失败 (\d+) 个$'), '{n} failed', {'n': 1}),
  // l10n 补全批 3（2026-11-13）：模板插值 pattern 清尾。
  _L10nPattern(RegExp(r'^第 ?(\d+) 轮$'), 'Round {n}', {'n': 1}),
  _L10nPattern(RegExp(r'^已运行 (\d+) 次$'), 'Run {n} times', {'n': 1}),
  _L10nPattern(RegExp(r'^移动「([\s\S]+)」$'), 'Move "{name}"', {'name': 1}),
  _L10nPattern(RegExp(r'^确定删除「([\s\S]+)」$'), 'Delete "{name}"?', {'name': 1}),
  _L10nPattern(RegExp(r'^已归档「([\s\S]+)」$'), 'Archived "{name}"', {'name': 1}),
  _L10nPattern(RegExp(r'^非图片附件（([\s\S]+)）$'), 'Non-image attachment ({type})', {'type': 1}),
  _L10nPattern(RegExp(r'^加载更多失败：([\s\S]+)$'), 'Failed to load more: {detail}', {'detail': 1}),

  _L10nPattern(RegExp(r'^加载失败：([\s\S]+)$'), 'Failed to load: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^回滚失败：([\s\S]+)$'), 'Rollback failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^回滚预检失败：([\s\S]+)$'), 'Rollback precheck failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^打开任务失败：([\s\S]+)$'), 'Failed to open task: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^停止未生效：([\s\S]+)$'), 'Stop did not take effect: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^压缩失败：([\s\S]+)$'), 'Compaction failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^操作失败：([\s\S]+)$'), 'Operation failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^技能列表获取失败：([\s\S]+)$'), 'Failed to fetch skills: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^分支信息加载失败：([\s\S]+)$'), 'Failed to load branch info: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^信任未生效（([\s\S]+)）——审核已更新，请返回重进$'), 'Trust not in effect ({reason}) — the review was updated, go back and re-enter', {'reason': 1}),
  _L10nPattern(RegExp(r'^切换失败（([\s\S]+)）；已挂起，将随下条消息提交$'), 'Switch failed ({detail}); queued and will submit with the next message', {'detail': 1}),
  _L10nPattern(RegExp(r'^刷新于 ([\s\S]+)$'), 'Refreshed at {time}', {'time': 1}),
  _L10nPattern(RegExp(r'^后台工作（(\d+) 项）$'), 'Background tasks ({n})', {'n': 1}),
  _L10nPattern(RegExp(r'^已更改 (\d+) 个文件$'), 'Changed {n} files', {'n': 1}),

  _L10nPattern(
    RegExp(r'^"([\s\S]+)"暂不支持在手机端预览，可保存后用系统应用打开$'),
    '"{name}" cannot be previewed on the phone. Save it and open with another app',
    {'name': 1},
  ),
  _L10nPattern(RegExp(r'^获取文件失败：([\s\S]+)$'), 'Failed to fetch file: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^附件读取失败：([\s\S]+)$'), 'Failed to read attachment: {detail}', {'detail': 1}),
  // l10n 补全批 2（2026-11-13）：插值串 pattern 全量补（缺口 50 条）。
  _L10nPattern(RegExp(r'^(\d+) 个文件\s*$'), '{n} files', {'n': 1}),
  _L10nPattern(RegExp(r'^(.+) (\d+) 个$'), '{label}: {n}', {'label': 1, 'n': 2}),
  _L10nPattern(RegExp(r'^(.+) (\d+) 个，(\d+) 个失败：([\s\S]+)$'), '{label}: {ok} done, {failed} failed: {preview}', {'label': 1, 'ok': 2, 'failed': 3, 'preview': 4}),
  _L10nPattern(RegExp(r'^(\d+) 项$'), '{n} items', {'n': 1}),
  _L10nPattern(RegExp(r'^([\s\S]+) API key（整理用）$'), '{provider} API key (for refining)', {'provider': 1}),
  _L10nPattern(RegExp(r'^(\d+) 个子代理$'), '{n} subagents', {'n': 1}),
  _L10nPattern(RegExp(r'^「([\s\S]+)」将在下条消息时生效（会话正忙）$'), '"{mode}" takes effect with the next message (session is busy)', {'mode': 1}),
  _L10nPattern(RegExp(r'^「([\s\S]+)」超过 20MB 上限$'), '"{name}" exceeds the 20MB limit', {'name': 1}),
  _L10nPattern(RegExp(r'^删除「([\s\S]+)」\?$'), 'Delete "{name}"?', {'name': 1}),
  _L10nPattern(RegExp(r'^删除账号 ([\s\S]+)\?$'), 'Delete account {label}?', {'label': 1}),
  _L10nPattern(RegExp(r'^加载更多失败：([\s\S]+)$'), 'Failed to load more: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^后台工作 · (\d+)$'), 'Background tasks · {n}', {'n': 1}),
  _L10nPattern(RegExp(r'^将把本轮对 (\d+) 个文件的修改恢复到本轮开始前$'), 'Restore changes to {n} files back to before this turn', {'n': 1}),
  _L10nPattern(RegExp(r'^将把本轮对 (\d+) 个文件的修改恢复到本轮开始前（含「([\s\S]+)」；撤销按文件逐个进行，越过安全边界的文件会被跳过）。聊天记录不受影响。$'), 'Restore changes to {n} files back to before this turn (including "{path}"; undo is per file — files past the safety boundary are skipped). Chat history is unaffected.', {'n': 1, 'path': 2}),
  _L10nPattern(RegExp(r'^工作区 Hook 审核 · (\d+) 项待信任$'), 'Workspace hook review · {n} pending trust', {'n': 1}),
  _L10nPattern(RegExp(r'^已上传 · ([\s\S]+)$'), 'Uploaded · {size}', {'size': 1}),
  _L10nPattern(RegExp(r'^已切换到 ([\s\S]+)$'), 'Switched to {branch}', {'branch': 1}),
  _L10nPattern(RegExp(r'^已归档的任务 \((\d+)\)$'), 'Archived tasks ({n})', {'n': 1}),
  _L10nPattern(RegExp(r'^应答发送失败，请重试：([\s\S]+)$'), 'Failed to send the response. Try again: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^排队中 \((\d+)\)$'), 'Queued ({n})', {'n': 1}),
  _L10nPattern(RegExp(r'^操作未生效（([\s\S]+)）$'), 'Operation did not take effect ({detail})', {'detail': 1}),
  _L10nPattern(RegExp(r'^新建于 ([\s\S]+)$'), 'Created in {workspace}', {'workspace': 1}),
  _L10nPattern(RegExp(r'^明细加载失败：([\s\S]+)$'), 'Failed to load details: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^最多 (\d+) 个附件$'), 'Up to {n} attachments', {'n': 1}),
  _L10nPattern(RegExp(r'^最近错误：([\s\S]+)$'), 'Last error: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^有 (\d+) 个档案数据损坏已跳过（重扫该电脑可恢复）$'), '{n} corrupted profiles skipped (re-scan the computer to recover)', {'n': 1}),
  _L10nPattern(RegExp(r'^正在切换到 ([\s\S]+)…$'), 'Switching to {branch}…', {'branch': 1}),
  _L10nPattern(RegExp(r'^正在创建项目 ([\s\S]+)…$'), 'Creating project {name}…', {'name': 1}),
  _L10nPattern(RegExp(r'^目录获取失败：([\s\S]+)$'), 'Failed to get the directory: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^等 (\d+) 项$'), '{n} items in total', {'n': 1}),
  _L10nPattern(RegExp(r'^编辑失败：([\s\S]+)$'), 'Edit failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^进入新项目失败：([\s\S]+)（可从项目列表手动打开）$'), 'Failed to enter the new project ({detail}) — open it manually from the project list', {'detail': 1}),
  _L10nPattern(RegExp(r'^重命名失败：([\s\S]+)$'), 'Rename failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^重置失败：([\s\S]+)$'), 'Reset failed: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^重置([\s\S]+)？$'), 'Reset {label}?', {'label': 1}),
  _L10nPattern(RegExp(r'^链接：([\s\S]+)$'), 'Link: {url}', {'url': 1}),
  _L10nPattern(RegExp(r'^页面加载失败（([\s\S]+)）$'), 'Page failed to load ({detail})', {'detail': 1}),
  _L10nPattern(RegExp(r'^顺序保存失败，请重试：([\s\S]+)$'), 'Sequential save failed. Try again: {detail}', {'detail': 1}),
  _L10nPattern(RegExp(r'^验证 (\d+)/(\d+)$'), 'Verified {passed}/{total}', {'passed': 1, 'total': 2}),
  _L10nPattern(RegExp(r'^该工作区有 (\d+) 个运行中任务。切分支对整个工作区全局生效（官方语义），运行中的会话也会受影响。确定切换到「([\s\S]+)」\?$'), 'This workspace has {n} running tasks. Branch switching affects the whole workspace (official semantics), including running sessions. Switch to "{branch}"?', {'n': 1, 'branch': 2}),
  _L10nPattern(RegExp(r'^该电脑当前绑定账号 ([\s\S]+)，将改为 ([\s\S]+)。改绑后旧账号在此电脑上的连接会失效。$'), 'This computer is currently bound to account {from}; it will switch to {to}. Connections from the old account on this computer will stop working.', {'from': 1, 'to': 2}),
  _L10nPattern(RegExp(r'^该任务的目录不在项目「([\s\S]+)」的文件夹列表里。\n「([\s\S]+)」$'), 'The task directory is not in the folder list of project "{name}".\n"{path}"', {'name': 1, 'path': 2}),

  _L10nPattern(RegExp(r'^已结束 (\d+)$'), 'Ended ({n})', {'n': 1}),
  _L10nPattern(RegExp(r'^加载更多（(\d+)/(\d+)）$'), 'Load more ({loaded}/{total})', {
    'loaded': 1,
    'total': 2,
  }),
  _L10nPattern(RegExp(r'^(\d+) 天（最长 (\d+)）$'), '{count} days (longest {max})', {
    'count': 1,
    'max': 2,
  }),
  _L10nPattern(
    RegExp(r'^连接恢复中…（([\s\S]+)）消息将在恢复后继续$'),
    'Reconnecting ({detail})',
    {'detail': 1},
  ),
  _L10nPattern(
    RegExp(r'^将消耗 1 次重置机会，立即重置([\s\S]+)的已用额度。$'),
    'This uses 1 reset credit to restore the {type} in full.',
    {'type': 1},
  ),
  _L10nPattern(RegExp(r'^(\d+) 天$'), '{count} days', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 次工具调用$'), '{count} tool calls', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 轮 · $'), '{count} turns · ', {'count': 1}),
  _L10nPattern(RegExp(r'^（最长 ([\s\S]+)）$'), '(Longest: {duration})', {
    'duration': 1,
  }),
  _L10nPattern(RegExp(r'^识别失败：([\s\S]+)$'), 'Recognition failed: {error}', {
    'error': 1,
  }),
  _L10nPattern(
    RegExp(r'^语音服务不可用：([\s\S]+)$'),
    'Voice service unavailable: {error}',
    {'error': 1},
  ),
  _L10nPattern(RegExp(r'^已按口语整理（([\s\S]+)）$'), 'Cleaned up with {provider}', {
    'provider': 1,
  }),
  _L10nPattern(
    RegExp(r'^附件超过 (\d+) 个，请先移除多余附件$'),
    'There are more than {count} attachments. Remove the extras first',
    {'count': 1},
  ),
  _L10nPattern(
    RegExp(r'^已搜索最近 (\d+) 行，更早内容未纳入$'),
    'Searched the latest {count} rows; earlier content is not included',
    {'count': 1},
  ),
  _L10nPattern(
    RegExp(r'^第 (\d+) 页渲染失败$'),
    'Failed to render page {page}',
    {'page': 1},
  ),
  _L10nPattern(
    RegExp(r'^产物已就绪（(\d+) 个）$'),
    'Artifacts ready ({count})',
    {'count': 1},
  ),
  _L10nPattern(
    RegExp(r'^附件需重新选择：([\s\S]+)（请先移除失效附件）$'),
    'Select these attachments again: {filenames} (remove unavailable attachments first)',
    {'filenames': 1},
  ),
  _L10nPattern(RegExp(r'^下次运行 ([\s\S]+)$'), 'Next run: {time}', {'time': 1}),
  _L10nPattern(RegExp(r'^已运行 (\d+) 次$'), '{count} runs', {'count': 1}),
  _L10nPattern(RegExp(r'^已归档的任务 \((\d+)\)$'), '{count} archived tasks', {
    'count': 1,
  }),
  _L10nPattern(RegExp(r'^归档于 ([\s\S]+)$'), 'Archived {time}', {'time': 1}),
  _L10nPattern(RegExp(r'^(\d+) 分钟后$'), 'In {count} min', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 小时后$'), 'In {count} hr', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 天后$'), 'In {count} days', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 分钟前$'), '{count} min ago', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 小时前$'), '{count} hr ago', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 天前$'), '{count} days ago', {'count': 1}),
  _L10nPattern(RegExp(r'^加载失败：([\s\S]+)$'), 'Failed to load: {error}', {
    'error': 1,
  }),
  _L10nPattern(
    RegExp(r'^页面加载失败（([\s\S]*)）$'),
    'Page failed to load ({error})',
    {'error': 1},
  ),
  _L10nPattern(RegExp(r'^第(\d+)轮$'), 'Iteration {count}', {'count': 1}),
  _L10nPattern(
    RegExp(r'^你不在时完成了 (\d+) 个任务$'),
    '{count} tasks completed while you were away',
    {'count': 1},
  ),
  _L10nPattern(RegExp(r'^展开剩余 (\d+) 项$'), 'Show remaining {count} items', {
    'count': 1,
  }),
  _L10nPattern(RegExp(r'^查阅 (\d+) 项$'), 'Explore {count} items', {'count': 1}),
  _L10nPattern(RegExp(r'^读取 · ([\s\S]+)$'), 'Read · {path}', {'path': 1}),
  _L10nPattern(RegExp(r'^运行命令 · ([\s\S]+)$'), 'Run command · {command}', {
    'command': 1,
  }),
  _L10nPattern(RegExp(r'^删除账号 ([\s\S]+)？$'), 'Delete account {account}?', {
    'account': 1,
  }),
  _L10nPattern(RegExp(r'^已置顶 (\d+)$'), '{count} pinned', {'count': 1}),
  _L10nPattern(RegExp(r'^当前账号 · ([\s\S]+)$'), 'Current account · {account}', {
    'account': 1,
  }),
  _L10nPattern(RegExp(r'^新建于 ([\s\S]+)$'), 'New in {workspace}', {
    'workspace': 1,
  }),
  _L10nPattern(RegExp(r'^桌面端 ([\s\S]+)$'), 'Desktop: {version}', {
    'version': 1,
  }),
  _L10nPattern(
    RegExp(r'^(\d+) 轮 · (\d+) 次工具调用$'),
    '{turns} turns · {tools} tool calls',
    {'turns': 1, 'tools': 2},
  ),
  _L10nPattern(
    RegExp(r'^回到本回合开始失败：([\s\S]*)$'),
    'Could not return to the start of this turn: {error}',
    {'error': 1},
  ),
  // ── 任务主页：多选操作栏与批量结果提示 ──
  _L10nPattern(RegExp(r'^已选 (\d+) 个$'), 'Selected {n}', {'n': 1}),
  _L10nPattern(RegExp(r'^删除选中的 (\d+) 个任务？$'), 'Delete {n} selected tasks?', {
    'n': 1,
  }),
  _L10nPattern(RegExp(r'^已归档 (\d+) 个$'), 'Archived {n}', {'n': 1}),
  _L10nPattern(RegExp(r'^已标为已读 (\d+) 个$'), 'Marked {n} as read', {'n': 1}),
  _L10nPattern(RegExp(r'^已删除 (\d+) 个$'), 'Deleted {n}', {'n': 1}),
  _L10nPattern(
    RegExp(r'^已归档 (\d+) 个，(\d+) 个失败：([\s\S]+)$'),
    'Archived {n}; {failed} failed: {names}',
    {'n': 1, 'failed': 2, 'names': 3},
  ),
  _L10nPattern(
    RegExp(r'^已标为已读 (\d+) 个，(\d+) 个失败：([\s\S]+)$'),
    'Marked {n} as read; {failed} failed: {names}',
    {'n': 1, 'failed': 2, 'names': 3},
  ),
  _L10nPattern(
    RegExp(r'^已删除 (\d+) 个，(\d+) 个失败：([\s\S]+)$'),
    'Deleted {n}; {failed} failed: {names}',
    {'n': 1, 'failed': 2, 'names': 3},
  ),
  // ── ：动态参数串 pattern（2026-11-04）──
  // 搜索分区头（带括号计数）/归档页/移动到项目/新建切换/任务菜单
  // run() 失败前缀（ASCII 冒号形态：snack('$failPrefix: $e')）。
  _L10nPattern(RegExp(r'^置顶 \((\d+)\)$'), 'Pinned ({n})', {'n': 1}),
  _L10nPattern(RegExp(r'^运行中 \((\d+)\)$'), 'Running ({n})', {'n': 1}),
  _L10nPattern(RegExp(r'^全部 \((\d+)\)$'), 'All ({n})', {'n': 1}),
  _L10nPattern(RegExp(r'^其他工作区 \((\d+)\)$'), 'Other workspaces ({n})', {
    'n': 1,
  }),
  _L10nPattern(
    RegExp(r'^没有匹配「([\s\S]+)」的任务，换个关键词试试$'),
    'No tasks matching “{query}”. Try another keyword',
    {'query': 1},
  ),
  _L10nPattern(
    RegExp(r'^没有匹配「([\s\S]+)」的任务：多个词需同时出现在同一任务$'),
    'No tasks matching “{query}”: all words must appear in the same task',
    {'query': 1},
  ),
  _L10nPattern(
    RegExp(r'^对话内容搜索暂不可用，已按标题/预览匹配\n没有匹配「([\s\S]+)」的任务$'),
    'Full-text search unavailable; matched by title/preview\nNo tasks matching “{query}”',
    {'query': 1},
  ),
  _L10nPattern(RegExp(r'^置顶操作失败: ([\s\S]+)$'), 'Pin failed: {error}', {
    'error': 1,
  }),
  _L10nPattern(RegExp(r'^重命名失败: ([\s\S]+)$'), 'Rename failed: {error}', {
    'error': 1,
  }),
  _L10nPattern(RegExp(r'^操作失败: ([\s\S]+)$'), 'Operation failed: {error}', {
    'error': 1,
  }),
  _L10nPattern(RegExp(r'^撤销失败: ([\s\S]+)$'), 'Undo failed: {error}', {
    'error': 1,
  }),
  _L10nPattern(RegExp(r'^删除失败: ([\s\S]+)$'), 'Delete failed: {error}', {
    'error': 1,
  }),
  _L10nPattern(RegExp(r'^归档失败: ([\s\S]+)$'), 'Archive failed: {error}', {
    'error': 1,
  }),
  // 全角冒号变体（goal_panel/subagents/archived 等直拼 '：$e' 处）。
  _L10nPattern(RegExp(r'^已归档「([\s\S]+)」$'), 'Archived “{title}”', {'title': 1}),
  _L10nPattern(RegExp(r'^已恢复「([\s\S]+)」$'), 'Restored “{title}”', {'title': 1}),
  _L10nPattern(RegExp(r'^已删除「([\s\S]+)」$'), 'Deleted “{title}”', {'title': 1}),
  _L10nPattern(
    RegExp(r'^将删除 (\d+) 个归档任务（不可恢复）。确定继续？$'),
    'This will delete {n} archived tasks (this cannot be undone). Continue?',
    {'n': 1},
  ),
  _L10nPattern(
    RegExp(r'^「([\s\S]+)」将被永久删除，不可恢复。$'),
    '“{title}” will be permanently deleted. This cannot be undone.',
    {'title': 1},
  ),
  _L10nPattern(RegExp(r'^已清理 (\d+) 个归档任务$'), 'Deleted {n} archived tasks', {
    'n': 1,
  }),
  _L10nPattern(RegExp(r'^已移动到 ([\s\S]+)$'), 'Moved to {name}', {'name': 1}),
  _L10nPattern(RegExp(r'^正在切换到 ([\s\S]+)…$'), 'Switching to {name}…', {
    'name': 1,
  }),
  _L10nPattern(
    RegExp(r'^切换失败，请重试：([\s\S]+)$'),
    'Switch failed. Try again: {error}',
    {'error': 1},
  ),
  _L10nPattern(RegExp(r'^移动「([\s\S]+)」到项目$'), 'Move “{title}” to a project', {
    'title': 1,
  }),
  _L10nPattern(
    RegExp(r'^该任务的目录不在项目「([\s\S]+)」的文件夹列表里。\n「([\s\S]+)」将被加入该项目，然后移动任务。$'),
    'This task’s folder is not in project “{name}”’s folder list.\n“{path}” will be added to the project, then the task will be moved.',
    {'name': 1, 'path': 2},
  ),
  // M3：分支弹层/git_branch_service/配对/账号。
  _L10nPattern(
    RegExp(
      r'^该工作区有 (\d+) 个运行中任务。切分支对整个工作区全局生效（官方语义），运行中的会话也会受影响。确定切换到「([\s\S]+)」？$',
    ),
    'This workspace has {n} running tasks. Switching branches applies to the whole workspace (official behavior) and affects running conversations too. Switch to “{branch}”?',
    {'n': 1, 'branch': 2},
  ),
  _L10nPattern(
    RegExp(r'^创建失败，请重试：([\s\S]+)$'),
    'Create failed. Try again: {error}',
    {'error': 1},
  ),
  _L10nPattern(
    RegExp(r'^分支信息加载失败：([\s\S]+)$'),
    'Failed to load branch info: {error}',
    {'error': 1},
  ),
  _L10nPattern(RegExp(r'^切换失败（([\s\S]+)）$'), 'Switch failed ({code})', {
    'code': 1,
  }),
  _L10nPattern(
    RegExp(r'^连接失败：([\s\S]+)\n（桌面端 ZCode 需处于运行状态）$'),
    'Connection failed: {error}\n(ZCode must be running on the desktop)',
    {'error': 1},
  ),
  _L10nPattern(
    RegExp(r'^连接失败：([\s\S]+)\n（桌面端需 3\.16\+ 且与手机同账号在线）$'),
    'Connection failed: {error}\n(The desktop needs 3.16+ and the same account signed in)',
    {'error': 1},
  ),
  _L10nPattern(RegExp(r'^连接失败：([\s\S]+)$'), 'Connection failed: {error}', {
    'error': 1,
  }),
  _L10nPattern(
    RegExp(r'^有 (\d+) 个档案数据损坏已跳过（重扫该电脑可恢复）$'),
    '{count} corrupted profiles were skipped (rescan the computer to recover)',
    {'count': 1},
  ),
  _L10nPattern(RegExp(r'^删除「([\s\S]+)」？$'), 'Delete “{name}”?', {'name': 1}),
  _L10nPattern(
    RegExp(r'^该账号名下有 (\d+) 台电脑档案。删除后这些电脑将无法连接（档案保留，重新登录该账号即可恢复）。$'),
    'This account has {count} computer profiles. After deletion, these computers cannot connect (the profiles are kept; sign in to this account again to restore them).',
    {'count': 1},
  ),
  // 工具组/反馈/分支/链接。
  _L10nPattern(RegExp(r'^终端 · (\d+) 个命令$'), 'Terminal · {n} commands', {
    'n': 1,
  }),
  _L10nPattern(
    RegExp(r'^终端 · (\d+) 个命令，(\d+) 个失败$'),
    'Terminal · {n} commands, {failed} failed',
    {'n': 1, 'failed': 2},
  ),
  _L10nPattern(RegExp(r'^已更改 (\d+) 个文件$'), '{n} files changed', {'n': 1}),
  _L10nPattern(RegExp(r'^1 个文件\s*$'), '1 file ', const {}),
  _L10nPattern(RegExp(r'^(\d+) 个文件\s*$'), '{n} files ', {'n': 1}),
  _L10nPattern(RegExp(r'^1 个文件已更改$'), '1 file changed', const {}),
  _L10nPattern(RegExp(r'^(\d+) 个文件已更改$'), '{n} files changed', {'n': 1}),
  // 时长片段（思考/工作条/Goal/重置倒计时共用；模板串拼接前先 tr 片段）。
  _L10nPattern(RegExp(r'^思考 · 持续了 ([\s\S]+)$'), 'Thought for {duration}', {
    'duration': 1,
  }),
  _L10nPattern(RegExp(r'^(\d+) 秒$'), '{count}s', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 分$'), '{count}m', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 分 (\d+) 秒$'), '{m}m {s}s', {'m': 1, 's': 2}),
  _L10nPattern(RegExp(r'^(\d+) 时$'), '{count}h', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 时 (\d+) 分$'), '{h}h {m}m', {'h': 1, 'm': 2}),
  _L10nPattern(RegExp(r'^(\d+) 天 (\d+) 时$'), '{d}d {h}h', {'d': 1, 'h': 2}),
  _L10nPattern(RegExp(r'^(\d+) 分钟$'), '{count} min', {'count': 1}),
  _L10nPattern(RegExp(r'^(\d+) 小时 (\d+) 分$'), '{h}h {m}m', {'h': 1, 'm': 2}),
  _L10nPattern(RegExp(r'^(\d+) 天 (\d+) 小时$'), '{d}d {h}h', {'d': 1, 'h': 2}),
  _L10nPattern(
    RegExp(r'^反馈未生效（([\s\S]+)），已还原$'),
    'Feedback not applied ({reason}); reverted',
    {'reason': 1},
  ),
  _L10nPattern(RegExp(r'^反馈失败：([\s\S]+)$'), 'Feedback failed: {error}', {'error': 1}),
  _L10nPattern(
    RegExp(r'^分支未创建（([\s\S]+)）$'),
    'Branch not created ({reason})',
    {'reason': 1},
  ),
  _L10nPattern(RegExp(r'^分支失败：([\s\S]+)$'), 'Branch failed: {error}', {'error': 1}),
  // 排队条/压缩。
  _L10nPattern(
    RegExp(r'^排队中 \((\d+)\) · 回合结束后自动发送$'),
    'Queued ({n}) · auto-send when the turn ends',
    {'n': 1},
  ),
  // 审批卡倒计时/计数条/题数按钮/工具权限标题/Goal/自动化。
  _L10nPattern(RegExp(r'^(\d+) 秒后自动结束$'), 'Auto-resolves in {count}s', {
    'count': 1,
  }),
  _L10nPattern(
    RegExp(r'^还有 (\d+) 个待处理，处理完当前后依次出现$'),
    '{count} more pending — they will appear one by one after the current one',
    {'count': 1},
  ),
  _L10nPattern(RegExp(r'^下一题（已选 (\d+) 题）$'), 'Next ({n} answered)', {'n': 1}),
  _L10nPattern(RegExp(r'^提交（已选 (\d+) 题）$'), 'Submit ({n} answered)', {'n': 1}),
  _L10nPattern(
    RegExp(r'^工具请求权限 · ([\s\S]*)$'),
    'Tool permission request · {tool}',
    {'tool': 1},
  ),
  _L10nPattern(
    RegExp(r'^应答发送失败，请重试：([\s\S]+)$'),
    'Failed to send your answer. Try again: {error}',
    {'error': 1},
  ),
  _L10nPattern(RegExp(r'^第 (\d+) 轮$'), 'Iteration {count}', {'count': 1}),
  _L10nPattern(RegExp(r'^验证 (\d+)/(\d+)$'), 'Verified {passed}/{total}', {
    'passed': 1,
    'total': 2,
  }),
  _L10nPattern(RegExp(r'^正在运行「([\s\S]+)」$'), 'Now running “{title}”', {
    'title': 1,
  }),
  _L10nPattern(RegExp(r'^已触发（([\s\S]+)）$'), 'Triggered ({status})', {
    'status': 1,
  }),
  // 重置礼包徽标（单机会）与弹层行副标题（倒计时段拼接前先 tr）。
  _L10nPattern(
    RegExp(r'^(\d+) 次重置额度 · 剩余 ([\s\S]+)$'),
    '{count} reset credit · {time} left',
    {'count': 1, 'time': 2},
  ),
  _L10nPattern(
    RegExp(r'^1 次 · 最快 ([\s\S]+)后过期$'),
    '1 reset credit · expires in {time}',
    {'time': 1},
  ),
  _L10nPattern(
    RegExp(r'^(\d+) 次 · 最快 ([\s\S]+)后过期$'),
    '{count} reset credits · first one expires in {time}',
    {'count': 1, 'time': 2},
  ),
  // 文件卡回滚族。
  _L10nPattern(
    RegExp(r'^回滚预检失败：([\s\S]+)$'),
    'Rollback pre-check failed: {error}',
    {'error': 1},
  ),
  _L10nPattern(
    RegExp(r'^明细加载失败：([\s\S]+)$'),
    'Failed to load details: {error}',
    {'error': 1},
  ),
  _L10nPattern(
    RegExp(r'^将把本轮对 (\d+) 个文件的修改恢复到本轮开始前。聊天记录不受影响。$'),
    'Changes to {n} files will be restored to the state before this turn. Chat history is not affected.',
    {'n': 1},
  ),
  _L10nPattern(
    RegExp(
      r'^将把本轮对 (\d+) 个文件的修改恢复到本轮开始前；(\d+) 个不能安全撤销、(\d+) 个已忽略（自动跳过）。聊天记录不受影响。$',
    ),
    'Changes to {n} files will be restored to the state before this turn; {unsafe} cannot be safely undone and {ignored} are ignored (skipped automatically). Chat history is not affected.',
    {'n': 1, 'unsafe': 2, 'ignored': 3},
  ),
  _L10nPattern(
    RegExp(
      r'^将把本轮对 (\d+) 个文件的修改恢复到本轮开始前（含「([\s\S]+)」；撤销按文件逐个进行，越过安全边界的文件会被跳过）。聊天记录不受影响。$',
    ),
    'Changes to {n} files will be restored to the state before this turn (including “{path}”; undo proceeds file by file, and files past the safety boundary are skipped). Chat history is not affected.',
    {'n': 1, 'path': 2},
  ),
  // FGS 常驻通知运行中后缀（标题为用户内容保持原文）。
  _L10nPattern(RegExp(r'^(\d+) 个任务运行中$'), '{count} task(s) running', {
    'count': 1,
  }),
  _L10nPattern(
    RegExp(r'^「([\s\S]+)」等 (\d+) 个任务运行中$'),
    '“{title}” — {count} task(s) running in total',
    {'title': 1, 'count': 2},
  ),
  // 工作流事件翻页 / Hook 审核 / 后台工作面板等组合串。
  _L10nPattern(RegExp(r'^加载更多失败：([\s\S]+)$'), 'Load more failed: {detail}', {
    'detail': 1,
  }),
  _L10nPattern(RegExp(r'^最早 (\d+) 条$'), 'Earliest {n}', {'n': 1}),
  _L10nPattern(
    RegExp(r'^最早 (\d+) 条 · 仍有更晚事件未加载$'),
    'Earliest {n} · later events not loaded',
    {'n': 1},
  ),
  _L10nPattern(
    RegExp(r'^已加载至 #(\d+) · 更晚事件未加载$'),
    'Loaded up to #{n} · later events not loaded',
    {'n': 1},
  ),
  _L10nPattern(RegExp(r'^信任失败：([\s\S]+)$'), 'Trust failed: {detail}', {
    'detail': 1,
  }),
  _L10nPattern(
    RegExp(r'^信任未生效（([\s\S]+)）——审核已更新，请返回重进$'),
    'Trust not applied ({reason}) — the review has changed; go back and re-enter',
    {'reason': 1},
  ),
  // 状态托盘（status-tray-1109）：词在 _zhEnWords，此为组合串。
  _L10nPattern(RegExp(r'^排队 (\d+) 条$'), 'Queued {n} entries', {'n': 1}),
  _L10nPattern(RegExp(r'^(\d+) 分钟内$'), 'within {n} min', {'n': 1}),
  _L10nPattern(
    RegExp(r'^(\d+) 类事件 · (\d+) 个钩子 · (\d+) 待审$'),
    '{events} event types · {hooks} hooks · {pending} pending',
    {'events': 1, 'hooks': 2, 'pending': 3},
  ),
  _L10nPattern(
    RegExp(r'^(\d+) 类事件 · (\d+) 个钩子 · (\d+) 待审 · 截止 (\d+) 分钟内$'),
    '{events} event types · {hooks} hooks · {pending} pending · due within {n} min',
    {'events': 1, 'hooks': 2, 'pending': 3, 'n': 4},
  ),
  _L10nPattern(
    RegExp(r'^(\d+) 类事件 · (\d+) 个钩子 · (\d+) 待审 · 截止 已到$'),
    '{events} event types · {hooks} hooks · {pending} pending · due now',
    {'events': 1, 'hooks': 2, 'pending': 3},
  ),
  _L10nPattern(
    RegExp(r'^(\d+) 类事件 · (\d+) 个钩子 · (\d+) 待审 · 截止 ([\s\S]+)$'),
    '{events} event types · {hooks} hooks · {pending} pending · due {due}',
    {'events': 1, 'hooks': 2, 'pending': 3, 'due': 4},
  ),
  _L10nPattern(
    RegExp(r'^([\s\S]+) · 后台 · 超时 (\d+)s$'),
    '{event} · background · timeout {n}s',
    {'event': 1, 'n': 2},
  ),
  _L10nPattern(
    RegExp(r'^([\s\S]+) · 前台 · 超时 (\d+)s$'),
    '{event} · foreground · timeout {n}s',
    {'event': 1, 'n': 2},
  ),
  // 工作流运行控制：fault 人话带诊断/异常后缀的拼接形态。
  _L10nPattern(
    RegExp(r'^脚本编译失败：([\s\S]+)$'),
    'Script compilation failed: {msg}',
    {'msg': 1},
  ),
  _L10nPattern(
    RegExp(r'^新运行启动失败：([\s\S]+)$'),
    'Failed to start the new run: {msg}',
    {'msg': 1},
  ),
  _L10nPattern(RegExp(r'^恢复失败：([\s\S]+)$'), 'Resume failed: {msg}', {'msg': 1}),
  _L10nPattern(RegExp(r'^调整失败：([\s\S]+)$'), 'Adjustment failed: {msg}', {
    'msg': 1,
  }),
  // v1.0.10 动态参数串。
  _L10nPattern(
    RegExp(r'^恢复失败，请重试：([\s\S]+)$'),
    'Failed to restore, please retry: {e}',
    {'e': 1},
  ),
  _L10nPattern(RegExp(r'^(\d+) 个参数$'), '{count} args', {'count': 1}),
  _L10nPattern(
    RegExp(r'^另有 (\d+) 个工作流文件解析失败，请在桌面端检查$'),
    '{count} workflow file(s) failed to parse; check on desktop',
    {'count': 1},
  ),
  _L10nPattern(RegExp(r'^运行 ([\s\S]+)$'), 'Run {name}', {'name': 1}),
  _L10nPattern(
    RegExp(r'^服务返回异常（HTTP (\d+)）$'),
    'Service error (HTTP {code})',
    {'code': 1},
  ),
  _L10nPattern(
    RegExp(r'^([\s\S]+) 接口地址必须为有效的 HTTPS 地址$'),
    '{name} base URL must be a valid HTTPS URL',
    {'name': 1},
  ),
  _L10nPattern(
    RegExp(r'^请填写「([\s\S]+)」的 API Key，或清空/删除该项$'),
    'Enter an API key for “{name}”, or clear/remove this entry',
    {'name': 1},
  ),
  _L10nPattern(
    RegExp(r'^将直连：([\s\S]+)（仅 GET，禁重定向）$'),
    'Direct GET (no redirects): {url}',
    {'url': 1},
  ),
  _L10nPattern(
    RegExp(r'^保存失败，请重试：([\s\S]+)$'),
    'Save failed, please retry: {e}',
    {'e': 1},
  ),
  _L10nPattern(
    RegExp(r'^5 小时请求数 剩余 ([\s\S]+) / ([\s\S]+)$'),
    '5h requests remaining {rem} / {lim}',
    {'rem': 1, 'lim': 2},
  ),
  _L10nPattern(
    RegExp(r'^5 小时请求数 剩余 ([\s\S]+)$'),
    '5h requests remaining {rem}',
    {'rem': 1},
  ),
  _L10nPattern(
    RegExp(r'^剩余 ([0-9.]+%)$'),
    '{pct} left',
    {'pct': 1},
  ),
  _L10nPattern(
    RegExp(r'^更新于 ([0-9:]+)$'),
    'Updated at {t}',
    {'t': 1},
  ),
  _L10nPattern(
    RegExp(r'^顺序保存失败，请重试：([\s\S]+)$'),
    'Failed to save order, please retry: {e}',
    {'e': 1},
  ),
  _L10nPattern(
    RegExp(r'^已更新到 v([\s\S]+)$'),
    'Updated to v{ver}',
    {'ver': 1},
  ),
  _L10nPattern(
    RegExp(r'^查看 v([\s\S]+) 新增功能与体验优化$'),
    'See what’s new in v{ver}',
    {'ver': 1},
  ),
  _L10nPattern(
    RegExp(r'^确认以账号「([\s\S]+)」领取「([\s\S]+)」$'),
    'Confirm claiming "{reward}" for account "{account}"',
    {'account': 1, 'reward': 2},
  ),
  _L10nPattern(
    RegExp(r'^有 (\d+) 个账号有待领取福利$'),
    '{count} accounts have unclaimed rewards',
    {'count': 1},
  ),
  _L10nPattern(
    RegExp(r'^重置 ([\s\S]+)$'),
    'Resets {time}',
    {'time': 1},
  ),
  // 参数化文案
  _L10nPattern(
    RegExp(r'^操作未生效（([\s\S]+)）$'),
    'Action did not take effect ({reason})',
    {'reason': 1},
  ),
  _L10nPattern(
    RegExp(r'^附件上传失败：([\s\S]+)（在输入框上方点重试）$'),
    'Attachment upload failed: {names} (tap retry above the input box)',
    {'names': 1},
  ),
  _L10nPattern(
    RegExp(r'^编辑失败：([\s\S]+)$'),
    'Edit failed: {error}',
    {'error': 1},
  ),
  _L10nPattern(
    RegExp(r'^订阅会话失败：([\s\S]+)$'),
    'Failed to subscribe to session: {error}',
    {'error': 1},
  ),
  _L10nPattern(
    RegExp(r'^停止失败：([\s\S]+)$'),
    'Stop failed: {error}',
    {'error': 1},
  ),
  _L10nPattern(
    RegExp(r'^同步失败：([\s\S]+)（当前显示本地缓存，点按重试）$'),
    'Sync failed: {error} (showing cached content; tap to retry)',
    {'error': 1},
  ),
  _L10nPattern(
    RegExp(r'^另有 1 个文件未展开$'),
    '1 more file not shown',
    const {},
  ),
  _L10nPattern(
    RegExp(r'^另有 (\d+) 个文件未展开$'),
    '{count} more files not shown',
    {'count': 1},
  ),
  _L10nPattern(
    RegExp(r'^1 个文件变更$'),
    '1 file changed',
    const {},
  ),
  _L10nPattern(
    RegExp(r'^(\d+) 个文件变更$'),
    '{count} files changed',
    {'count': 1},
  ),
];
