// 测试夹具的本地时区分钟文本：与运行测试的机器时区一致，避免把 UTC+8 写死。
String localIsoMinuteText(String iso) {
  final value = DateTime.parse(iso).toLocal();
  String two(int part) => part.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}
