import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/attachment_preview.dart';
import 'package:zpocket/ui/attachments_compose.dart';

/// 上传附件时按扩展名声明的 MIME（桌面端 4.2.3 修复「手机端无法上传
/// 二进制文件」后的对位：ZPocket 本就能上传任意二进制，这里补齐的是
/// 官方文本类与 Office 白名单的类型声明）。
void main() {
  test('图片／视频／PDF／压缩包保持原有类型，大小写不敏感', () {
    expect(attachmentMimeOfExtension('PNG'), 'image/png');
    expect(attachmentMimeOfExtension('jpg'), 'image/jpeg');
    expect(attachmentMimeOfExtension('JPEG'), 'image/jpeg');
    expect(attachmentMimeOfExtension('mp4'), 'video/mp4');
    expect(attachmentMimeOfExtension('mov'), 'video/quicktime');
    expect(attachmentMimeOfExtension('pdf'), 'application/pdf');
    expect(attachmentMimeOfExtension('zip'), 'application/zip');
    expect(attachmentMimeOfExtension('json'), 'application/json');
    expect(attachmentMimeOfExtension('csv'), 'text/csv');
    expect(attachmentMimeOfExtension('htm'), 'text/html');
  });

  test('官方文本类扩展名全部声明为纯文本（.ts 不再当未知二进制）', () {
    // 官方 TEXT_LIKE_ATTACHMENT_EXTENSION 全集。
    const textLike = [
      'cjs', 'conf', 'cpp', 'cs', 'css', 'csv', 'go', 'h', 'hpp', 'html',
      'ini', 'java', 'js', 'json', 'jsx', 'log', 'md', 'mjs', 'py', 'rs',
      'sh', 'sql', 'toml', 'ts', 'tsx', 'txt', 'xml', 'yaml', 'yml',
    ];
    for (final ext in textLike) {
      final mime = attachmentMimeOfExtension(ext);
      expect(
        isTextLikeAttachmentMimeType(mime),
        isTrue,
        reason: '.$ext 声明为 $mime，必须是官方认得的文本类',
      );
    }
    expect(attachmentMimeOfExtension('ts'), 'text/plain');
    expect(attachmentMimeOfExtension('py'), 'text/plain');
  });

  test('Office 四件套给出准确的 OpenXML 类型；旧版 .doc 不在白名单，保持未知', () {
    expect(
      attachmentMimeOfExtension('docx'),
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    );
    expect(
      attachmentMimeOfExtension('xlsx'),
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    expect(
      attachmentMimeOfExtension('xlsm'),
      'application/vnd.ms-excel.sheet.macroEnabled.12',
    );
    expect(
      attachmentMimeOfExtension('PPTX'),
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    );
    expect(attachmentMimeOfExtension('doc'), 'application/octet-stream');
  });

  test('表外与无扩展名声明为未知二进制——仍可上传，只是类型未知', () {
    expect(attachmentMimeOfExtension('apk'), 'application/octet-stream');
    expect(attachmentMimeOfExtension('bin'), 'application/octet-stream');
    expect(attachmentMimeOfExtension(''), 'application/octet-stream');
  });

  test('声明出的类型在手机端预览分类上与扩展名判定一致', () {
    for (final ext in ['py', 'ts', 'yaml', 'xml']) {
      expect(
        resolveAttachmentPreviewKind('a.$ext', attachmentMimeOfExtension(ext)),
        AttachmentPreviewKind.text,
        reason: '.$ext',
      );
    }
    for (final ext in ['docx', 'xlsx', 'pptx']) {
      expect(
        resolveAttachmentPreviewKind('a.$ext', attachmentMimeOfExtension(ext)),
        AttachmentPreviewKind.office,
        reason: '.$ext',
      );
    }
    // 图片仍是图片（缩略图网格依赖 image/ 前缀）。
    expect(
      resolveAttachmentPreviewKind('a.PNG', attachmentMimeOfExtension('PNG')),
      AttachmentPreviewKind.image,
    );
  });
}
