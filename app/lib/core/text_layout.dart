import 'package:flutter/material.dart';

/// 单行文字的自然宽度，口径与 [Text] 一致：合并所在处的默认文字样式、
/// 跟随系统字号缩放、按文字方向排布。
///
/// 只用于布局取舍（「放得下才同行」「放得下按原字号显示」一类），调用方
/// 仍须保留受限布局与兜底，不要用它代替真正的布局。
double naturalLineWidth(
  BuildContext context,
  String text,
  TextStyle style, {
  TextAlign? textAlign,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textAlign: textAlign ?? TextAlign.start,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
