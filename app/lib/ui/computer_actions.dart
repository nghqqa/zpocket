import 'package:flutter/material.dart' hide Text;

import '../core/localized_text.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../transport/z_transport.dart';
import 'app_widgets.dart';

/// 电脑档案的改名/移除（电脑切换面板与账号连线图共用；2026-11-28 从
/// profiles_sheet 抽出——两处此前各写一份对话框）。成功/失败都会给
/// SnackBar 反馈，返回是否真的改了档案。
Future<bool> renameComputerWithDialog(
  BuildContext context,
  AppState app,
  DeviceProfile profile,
) async {
  final controller = TextEditingController(text: profile.label);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('重命名电脑'),
      content: TextField(
        controller: controller,
        autofocus: true,
        style: const TextStyle(fontSize: AppType.mobileInputSafe),
        decoration: InputDecoration(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    ),
  );
  // 对话框关闭后释放（原泄漏——每 rename 一次漏一个）。showDialog 的
  // future 在 pop 瞬间完成，退场动画（~200ms）里 dialog 树仍存活——延后
  // 到动画结束后再 dispose，防动画期编辑事件触碰已 dispose 的 controller。
  Future.delayed(const Duration(milliseconds: 400), controller.dispose);
  if (name == null || name.isEmpty) return false;
  try {
    await app.renameComputer(profile, name);
    if (!context.mounted) return true;
    _toast(context, tr('已重命名'));
    return true;
  } catch (e) {
    if (!context.mounted) return false;
    _toast(context, '${tr('重命名失败：')}$e');
    return false;
  }
}

Future<bool> removeComputerWithConfirm(
  BuildContext context,
  AppState app,
  DeviceProfile profile,
) async {
  final ok = await showConfirmDialog(
    context,
    title: '删除「${profile.label}」？',
    message: '仅移除本机保存的连接档案，不影响电脑端。需要时可重新扫码添加。',
  );
  if (!ok) return false;
  try {
    await app.removeComputer(profile);
    if (!context.mounted) return true;
    _toast(context, tr('已删除'));
    return true;
  } catch (e) {
    if (!context.mounted) return false;
    _toast(context, '${tr('删除失败：')}$e');
    return false;
  }
}

void _toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(text, translate: false),
      duration: const Duration(seconds: 2),
    ),
  );
}
