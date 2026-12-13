// 当前模型 → 套餐查询范围（「当前用的套餐还剩多少」的取数口径）。
//
// 官方桌面端只认六个内置账号 provider（`BUILTIN_MODEL_PROVIDER_IDS`）：
// `account:{zai|bigmodel}-{individual-coding-plan|team-coding-plan|start-plan}`。
// 闲时/高速卡是母套餐派生的执行入口、不是独立套餐（id 里没有 coding-plan
// 字样），额度按母套餐查；自定义 API provider 没有套餐额度可查，兜底归调用方。

const planKindIndividual = 'individual-coding-plan';
const planKindTeam = 'team-coding-plan';
const planKindStart = 'start-plan';

/// provider id 里的套餐档；不是套餐 provider＝null。
String? planKindOfProvider(String? providerId) {
  final id = providerId ?? '';
  if (id.contains('start-plan')) return planKindStart;
  if (id.contains('team-coding-plan')) return planKindTeam;
  if (id.contains('coding-plan')) return planKindIndividual;
  return null;
}

/// provider id 里的账号家族；认不出＝null。
String? planFamilyOfProvider(String? providerId) {
  final id = (providerId ?? '').toLowerCase();
  if (id.contains('zai')) return 'zai';
  if (id.contains('bigmodel')) return 'bigmodel';
  return null;
}

/// 同一条优先级链上第一个认得出的结果：挂起的模型选择 → 当前会话 → 其余会话。
///
/// 挂起选择排在最前：在已有会话里选了另一个套餐的模型，额度要立刻按新套餐
/// 查（发送后配置落地，范围不变）。此前「当前会话优先」把挂起选择压掉，
/// 要等陈旧判据才换过来。
T? _firstResolved<T>(
  String? draftProvider,
  String? currentProvider,
  Iterable<String> allProviders,
  T? Function(String? providerId) resolve,
) {
  final draft = resolve(draftProvider);
  if (draft != null) return draft;
  final current = resolve(currentProvider);
  if (current != null) return current;
  for (final other in allProviders) {
    final hit = resolve(other);
    if (hit != null) return hit;
  }
  return null;
}

/// 其余会话里用来兜底的**那一个** provider：档位按 Start → 团队 → 个人 取
/// 第一个命中，家族再从同一个 provider 上取。家族与档位必须出自同一个
/// provider——各取各的会拼出「zai 的 Start Plan」这种该账号并不存在的组合。
/// 都没有档位时退而取第一个认得出家族的（如闲时/高速这类派生 provider）。
String? _fallbackProvider(Iterable<String> allProviders) {
  for (final kind in const [planKindStart, planKindTeam, planKindIndividual]) {
    for (final p in allProviders) {
      if (planKindOfProvider(p) == kind) return p;
    }
  }
  for (final p in allProviders) {
    if (planFamilyOfProvider(p) != null) return p;
  }
  return null;
}

/// 套餐档位：挂起选择 → 当前会话 → 其余会话；认不出返回 null（调用方给
/// 默认档）。其余会话保底沿用老口径——有过 Start Plan 会话就按 Start Plan。
String? inferPlanKind({
  String? currentProvider,
  String? draftProvider,
  Iterable<String> allProviders = const [],
}) {
  final own = _firstResolved(
    draftProvider,
    currentProvider,
    const [],
    planKindOfProvider,
  );
  if (own != null) return own;
  return planKindOfProvider(_fallbackProvider(allProviders));
}

/// 账号家族（zai / bigmodel），与 [inferPlanKind] 同一条优先级链；认不出
/// 返回 null（调用方给默认值）。其余会话兜底与档位取自同一个 provider。
String? inferPlanFamily({
  String? currentProvider,
  String? draftProvider,
  Iterable<String> allProviders = const [],
}) {
  final own = _firstResolved(
    draftProvider,
    currentProvider,
    const [],
    planFamilyOfProvider,
  );
  if (own != null) return own;
  return planFamilyOfProvider(_fallbackProvider(allProviders));
}
