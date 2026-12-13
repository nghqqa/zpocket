// 会话附件的预览类别（对齐官方桌面端：packages/shared/src/media-preview.ts
// 「附件预览落点」规则，4.1.x 起生效、4.2.0 未变）。官方把「App 里能不能点开」
// 与「桌面端 attachment/read 精确授权放行哪些类型」做成同一份白名单，两侧不
// 漂移；手机端照搬这份数据，避免出现「手机认为能看、桌面端拒绝读取」。
//
// 手机端落地范围：图片（原有）、文本类、PDF
// （走 companion/pdf 通道逐页光栅化）。Office 与视频协议已放行，但手机
// 没有渲染器，仍提示到电脑端查看。

enum AttachmentPreviewKind { image, text, pdf, video, office, unsupported }

/// 官方 TEXT_LIKE_ATTACHMENT_EXTENSION（media-preview.ts:33-34）。
final RegExp _textLikeAttachmentExtension = RegExp(
  r'\.(cjs|conf|cpp|cs|css|csv|go|h|hpp|html|ini|java|js|json|jsx|log|md|mjs|py|rs|sh|sql|toml|ts|tsx|txt|xml|yaml|yml)$',
  caseSensitive: false,
);

/// 官方 TEXT_LIKE_APPLICATION_MIME_TYPES（media-preview.ts:36-45）。
const Set<String> _textLikeApplicationMimeTypes = {
  'application/json',
  'application/xml',
  'application/yaml',
  'application/x-yaml',
  'application/javascript',
  'application/x-sh',
  'application/sql',
  'application/toml',
};

/// 官方 OFFICE_ATTACHMENT_EXTENSION（media-preview.ts:78；旧版 .doc 不支持）。
final RegExp _officeAttachmentExtension = RegExp(
  r'\.(docx|xls|xlsm|xlsx|pptx)$',
  caseSensitive: false,
);

/// 官方 normalizeMimeType：取分号前、去空白、转小写。
String _normalizeMime(String value) {
  final cut = value.indexOf(';');
  return (cut < 0 ? value : value.substring(0, cut)).trim().toLowerCase();
}

/// 官方 isTextLikeMimeType：只按 mime 判文本类。
bool isTextLikeAttachmentMimeType(String mimeType) {
  final mime = _normalizeMime(mimeType);
  return mime.startsWith('text/') || _textLikeApplicationMimeTypes.contains(mime);
}

/// 官方 isTextLikeAttachmentFile：mime 或文件名（扩展名）任一命中即文本类。
bool isTextLikeAttachmentFile(String fileName, String mimeType) =>
    isTextLikeAttachmentMimeType(mimeType) ||
    _textLikeAttachmentExtension.hasMatch(fileName);

/// 官方 resolveAttachmentSidePanePreviewKind：图片走大图预览，其余按
/// PDF → 视频 → Office → 文本 的顺序归类；都不命中＝不支持。
AttachmentPreviewKind resolveAttachmentPreviewKind(
  String fileName,
  String mimeType,
) {
  final mime = _normalizeMime(mimeType);
  if (mime.startsWith('image/')) return AttachmentPreviewKind.image;
  if (mime == 'application/pdf' ||
      RegExp(r'\.pdf$', caseSensitive: false).hasMatch(fileName)) {
    return AttachmentPreviewKind.pdf;
  }
  if (mime.startsWith('video/')) return AttachmentPreviewKind.video;
  if (_officeAttachmentExtension.hasMatch(fileName)) {
    return AttachmentPreviewKind.office;
  }
  return isTextLikeAttachmentFile(fileName, mime)
      ? AttachmentPreviewKind.text
      : AttachmentPreviewKind.unsupported;
}

/// 文本附件在手机上预览的大小上限：读取前先按附件自带的大小判断，超过就
/// 不拉整包、提示到电脑端查看。取值与文本预览页的钳制上限
/// （ui/file_preview.dart 的 kConversationTextPreviewMaxBytes）相同——两处
/// 必须一致，否则介于两者之间的文件会被拉回来又被预览页截断（有测试钉住）。
const int kAttachmentTextPreviewMaxBytes = 512 * 1024;
