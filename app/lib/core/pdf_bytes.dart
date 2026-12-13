/// PDF 文件签名的宽容嗅探：允许 BOM 与前导 ASCII 空白。
library;

bool sniffPdfMagic(List<int> bytes) {
  var index = 0;
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    index = 3;
  }
  while (index < bytes.length &&
      (bytes[index] == 0x20 ||
          bytes[index] == 0x09 ||
          bytes[index] == 0x0A ||
          bytes[index] == 0x0D)) {
    index++;
  }
  if (index + 5 > bytes.length) return false;
  return bytes[index] == 0x25 &&
      bytes[index + 1] == 0x50 &&
      bytes[index + 2] == 0x44 &&
      bytes[index + 3] == 0x46 &&
      bytes[index + 4] == 0x2D;
}
