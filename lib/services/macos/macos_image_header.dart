import 'dart:io';
import 'dart:typed_data';

class MacosImageHeader {
  final int width;
  final int height;
  final bool isAnimated;

  const MacosImageHeader({
    required this.width,
    required this.height,
    this.isAnimated = false,
  });

  /// Fast header-only reader for PNG, JPEG, GIF, WebP, BMP without decoding full pixels.
  static MacosImageHeader? readSync(String path) {
    RandomAccessFile? raf;
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final len = file.lengthSync();
      if (len < 16) return null;

      raf = file.openSync();
      final headLen = len < 65536 ? len : 65536;
      final bytes = raf.readSync(headLen);
      if (bytes.length < 16) return null;

      // PNG: 89 50 4E 47 0D 0A 1A 0A
      if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 && bytes.length >= 24) {
        final w = _be32(bytes, 16);
        final h = _be32(bytes, 20);
        return MacosImageHeader(width: w, height: h);
      }

      // GIF: "GIF87a" or "GIF89a"
      if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes.length >= 10) {
        final w = _le16(bytes, 6);
        final h = _le16(bytes, 8);
        return MacosImageHeader(width: w, height: h, isAnimated: true);
      }

      // BMP: "BM"
      if (bytes[0] == 0x42 && bytes[1] == 0x4D && bytes.length >= 26) {
        final w = _le32(bytes, 18).abs();
        final h = _le32(bytes, 22).abs();
        return MacosImageHeader(width: w, height: h);
      }

      // WebP: "RIFF" .... "WEBP"
      if (bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46 &&
          bytes[8] == 0x57 &&
          bytes[9] == 0x45 &&
          bytes[10] == 0x42 &&
          bytes[11] == 0x50 &&
          bytes.length >= 30) {
        final chunk = String.fromCharCodes(bytes.sublist(12, 16));
        if (chunk == 'VP8X' && bytes.length >= 30) {
          final flags = bytes[20];
          final animated = (flags & 0x02) != 0;
          final w = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
          final h = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
          return MacosImageHeader(width: w, height: h, isAnimated: animated);
        } else if (chunk == 'VP8 ' && bytes.length >= 30) {
          final w = _le16(bytes, 26) & 0x3FFF;
          final h = _le16(bytes, 28) & 0x3FFF;
          return MacosImageHeader(width: w, height: h);
        } else if (chunk == 'VP8L' && bytes.length >= 25) {
          final b0 = bytes[21];
          final b1 = bytes[22];
          final b2 = bytes[23];
          final b3 = bytes[24];
          final w = 1 + (b0 | ((b1 & 0x3F) << 8));
          final h = 1 + (((b1 & 0xC0) >> 6) | (b2 << 2) | ((b3 & 0x0F) << 10));
          return MacosImageHeader(width: w, height: h);
        }
      }

      // JPEG: FF D8
      if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
        var i = 2;
        while (i + 9 < bytes.length) {
          if (bytes[i] != 0xFF) {
            i++;
            continue;
          }
          final marker = bytes[i + 1];
          if (marker == 0xFF) {
            i++;
            continue;
          }
          // SOF0..SOF3, SOF5..SOF7, SOF9..SOF11, SOF13..SOF15
          final isSof =
              (marker >= 0xC0 && marker <= 0xC3) ||
              (marker >= 0xC5 && marker <= 0xC7) ||
              (marker >= 0xC9 && marker <= 0xCB) ||
              (marker >= 0xCD && marker <= 0xCF);
          if (isSof) {
            final h = _be16(bytes, i + 5);
            final w = _be16(bytes, i + 7);
            return MacosImageHeader(width: w, height: h);
          }
          if (marker == 0xD9 || marker == 0xDA) break;
          final segLen = _be16(bytes, i + 2);
          if (segLen < 2) break;
          i += 2 + segLen;
        }
      }
    } catch (_) {
      // ignore malformed headers
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
    return null;
  }

  static int _be16(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
  static int _le16(Uint8List b, int o) => b[o] | (b[o + 1] << 8);
  static int _be32(Uint8List b, int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  static int _le32(Uint8List b, int o) {
    final v = b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
    return v >= 0x80000000 ? v - 0x100000000 : v;
  }
}

/// Extension -> MIME type mapping for macOS filesystem media scanning.
String? macosMimeTypeForPath(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return null;
  final ext = path.substring(dot + 1).toLowerCase();
  return _extToMime[ext];
}

const Map<String, String> _extToMime = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'gif': 'image/gif',
  'bmp': 'image/bmp',
  'heic': 'image/heic',
  'heif': 'image/heif',
  'avif': 'image/avif',
  'tif': 'image/tiff',
  'tiff': 'image/tiff',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'mov': 'video/quicktime',
  'mkv': 'video/x-matroska',
  'webm': 'video/webm',
  'avi': 'video/x-msvideo',
};

/// Stable positive 31-bit content ID derived from file path.
int macosContentIdForPath(String path) {
  var hash = 0x811c9dc5;
  for (final codeUnit in path.codeUnits) {
    hash ^= codeUnit;
    hash = (hash * 0x01000193) & 0x7FFFFFFF;
  }
  return hash == 0 ? 1 : hash;
}

/// Convert a file:// URI or raw filesystem path into a filesystem path.
String macosUriToPath(String uriOrPath) {
  if (uriOrPath.startsWith('file://')) {
    try {
      return Uri.parse(uriOrPath).toFilePath();
    } catch (_) {}
  }
  return uriOrPath;
}
