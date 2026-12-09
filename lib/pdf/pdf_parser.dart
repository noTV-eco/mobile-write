// Minimal read-only PDF parser: page sizes and page text (for search). Handles
// classic xref files and PDF 1.5 object streams, FlateDecode content and
// ToUnicode CMaps. It never throws for a damaged file; missing parts just
// produce empty text. Rendering is done by the platform (see pdf_engine.dart).
import 'dart:io' show ZLibCodec;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Size;

class PdfRef {
  const PdfRef(this.num, this.gen);
  final int num, gen;
}

class PdfName {
  const PdfName(this.name);
  final String name;
  @override
  bool operator ==(Object other) => other is PdfName && other.name == name;
  @override
  int get hashCode => name.hashCode;
  @override
  String toString() => '/$name';
}

class PdfString {
  const PdfString(this.bytes);
  final List<int> bytes;
}

class PdfStream {
  PdfStream(this.dict, this.raw);
  final Map<String, Object?> dict;
  final Uint8List raw;
}

class PdfPageInfo {
  const PdfPageInfo(this.size, this.text);

  /// Page size in points (1/72 in), rotation applied.
  final Size size;
  final String text;
}

class _Lexer {
  _Lexer(this.s, [this.i = 0]);
  final Uint8List s;
  int i;

  static bool isWs(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00;
  static bool isDelim(int c) => c == 0x28 || c == 0x29 || c == 0x3C || c == 0x3E || c == 0x5B || c == 0x5D || c == 0x7B || c == 0x7D || c == 0x2F || c == 0x25;

  void skipWs() {
    while (i < s.length) {
      final c = s[i];
      if (isWs(c)) {
        i++;
      } else if (c == 0x25) {
        while (i < s.length && s[i] != 0x0A && s[i] != 0x0D) {
          i++;
        }
      } else {
        break;
      }
    }
  }

  /// Parses one value. Returns a sentinel String for bare keywords/operators.
  Object? value() {
    skipWs();
    if (i >= s.length) return null;
    final c = s[i];
    if (c == 0x2F) {
      i++;
      final b = StringBuffer();
      while (i < s.length && !isWs(s[i]) && !isDelim(s[i])) {
        if (s[i] == 0x23 && i + 2 < s.length) {
          b.writeCharCode(int.tryParse(String.fromCharCodes(s.sublist(i + 1, i + 3)), radix: 16) ?? 0x3F);
          i += 3;
        } else {
          b.writeCharCode(s[i++]);
        }
      }
      return PdfName(b.toString());
    }
    if (c == 0x3C && i + 1 < s.length && s[i + 1] == 0x3C) {
      i += 2;
      final m = <String, Object?>{};
      while (true) {
        skipWs();
        if (i >= s.length) return m;
        if (s[i] == 0x3E && i + 1 < s.length && s[i + 1] == 0x3E) {
          i += 2;
          return m;
        }
        final k = value();
        if (k is! PdfName) {
          if (k == null) return m;
          continue;
        }
        m[k.name] = value();
      }
    }
    if (c == 0x3C) {
      i++;
      final hex = <int>[];
      while (i < s.length && s[i] != 0x3E) {
        if (!isWs(s[i])) hex.add(s[i]);
        i++;
      }
      i++;
      if (hex.length.isOdd) hex.add(0x30);
      final out = <int>[];
      for (var k = 0; k + 1 < hex.length; k += 2) {
        out.add(int.tryParse(String.fromCharCodes([hex[k], hex[k + 1]]), radix: 16) ?? 0);
      }
      return PdfString(out);
    }
    if (c == 0x28) {
      i++;
      var depth = 1;
      final out = <int>[];
      while (i < s.length) {
        final ch = s[i++];
        if (ch == 0x5C && i < s.length) {
          final e = s[i++];
          switch (e) {
            case 0x6E:
              out.add(0x0A);
            case 0x72:
              out.add(0x0D);
            case 0x74:
              out.add(0x09);
            case 0x62:
              out.add(0x08);
            case 0x66:
              out.add(0x0C);
            case 0x0D:
              if (i < s.length && s[i] == 0x0A) i++;
            case 0x0A:
              break;
            default:
              if (e >= 0x30 && e <= 0x37) {
                var v = e - 0x30;
                for (var k = 0; k < 2 && i < s.length && s[i] >= 0x30 && s[i] <= 0x37; k++) {
                  v = v * 8 + s[i++] - 0x30;
                }
                out.add(v & 0xFF);
              } else {
                out.add(e);
              }
          }
        } else if (ch == 0x28) {
          depth++;
          out.add(ch);
        } else if (ch == 0x29) {
          depth--;
          if (depth == 0) break;
          out.add(ch);
        } else {
          out.add(ch);
        }
      }
      return PdfString(out);
    }
    if (c == 0x5B) {
      i++;
      final list = <Object?>[];
      while (true) {
        skipWs();
        if (i >= s.length) return list;
        if (s[i] == 0x5D) {
          i++;
          return list;
        }
        final v = value();
        if (v == null && i >= s.length) return list;
        list.add(v);
        _foldRef(list);
      }
    }
    if (c == 0x5D || c == 0x3E || c == 0x29 || c == 0x7B || c == 0x7D) {
      i++;
      return String.fromCharCode(c);
    }
    final start = i;
    while (i < s.length && !isWs(s[i]) && !isDelim(s[i])) {
      i++;
    }
    final tok = String.fromCharCodes(s.sublist(start, i));
    final n = num.tryParse(tok);
    if (n != null) return n;
    if (tok == 'true') return true;
    if (tok == 'false') return false;
    if (tok == 'null') return null;
    return tok; // keyword / operator
  }

  /// Converts trailing `n g R` in a list into a [PdfRef].
  static void _foldRef(List<Object?> list) {
    if (list.length >= 3 && list.last == 'R' && list[list.length - 2] is int && list[list.length - 3] is int) {
      final g = list[list.length - 2] as int, n = list[list.length - 3] as int;
      list.removeRange(list.length - 3, list.length);
      list.add(PdfRef(n, g));
    }
  }
}

class PdfDocumentParser {
  PdfDocumentParser(this.bytes);
  final Uint8List bytes;
  final Map<int, Object?> _objects = {};
  final Map<int, (int, int)> _inObjStm = {};
  bool encrypted = false;
  Map<String, Object?> _trailer = {};

  static List<PdfPageInfo> parse(Uint8List bytes) {
    try {
      return PdfDocumentParser(bytes)._run();
    } catch (_) {
      return const [];
    }
  }

  List<PdfPageInfo> _run() {
    _scanObjects();
    final root = _resolve(_trailer['Root']) ?? _findCatalog();
    if (root is! Map) return const [];
    final pages = <PdfPageInfo>[];
    _walk(_resolve(root['Pages']), {}, pages, 0);
    return pages;
  }

  /// Finds `n g obj` headers anywhere (robust against broken xref tables).
  void _scanObjects() {
    final s = bytes;
    for (var i = 0; i < s.length - 4; i++) {
      // look for "obj" preceded by whitespace and digits
      if (s[i] == 0x6F && s[i + 1] == 0x62 && s[i + 2] == 0x6A && (i == 0 || _Lexer.isWs(s[i - 1]))) {
        var j = i - 1;
        while (j >= 0 && _Lexer.isWs(s[j])) {
          j--;
        }
        final genEnd = j + 1;
        while (j >= 0 && s[j] >= 0x30 && s[j] <= 0x39) {
          j--;
        }
        if (j + 1 == genEnd) continue;
        final gen = int.tryParse(String.fromCharCodes(s.sublist(j + 1, genEnd)));
        while (j >= 0 && _Lexer.isWs(s[j])) {
          j--;
        }
        final numEnd = j + 1;
        while (j >= 0 && s[j] >= 0x30 && s[j] <= 0x39) {
          j--;
        }
        if (j + 1 == numEnd || gen == null) continue;
        final num = int.tryParse(String.fromCharCodes(s.sublist(j + 1, numEnd)));
        if (num == null) continue;
        final lx = _Lexer(s, i + 3);
        final v = lx.value();
        Object? obj = v;
        if (v is Map<String, Object?>) {
          lx.skipWs();
          if (lx.i + 6 <= s.length && String.fromCharCodes(s.sublist(lx.i, lx.i + 6)) == 'stream') {
            var start = lx.i + 6;
            if (start < s.length && s[start] == 0x0D) start++;
            if (start < s.length && s[start] == 0x0A) start++;
            final len = v['Length'];
            var end = len is int && start + len <= s.length ? start + len : _indexOf(s, 'endstream', start);
            if (end < 0) end = s.length;
            obj = PdfStream(v, Uint8List.sublistView(s, start, end));
            i = end;
          }
          if (v['Type'] == const PdfName('XRef')) _trailer = {..._trailer, ...v};
        }
        _objects[num] = obj;
      }
      // trailer dictionaries (classic xref)
      if (s[i] == 0x74 && i + 7 < s.length && String.fromCharCodes(s.sublist(i, i + 7)) == 'trailer') {
        final v = _Lexer(s, i + 7).value();
        if (v is Map<String, Object?>) _trailer = {..._trailer, ...v};
      }
    }
    if (_trailer.containsKey('Encrypt')) encrypted = true;
    // Unpack object streams.
    for (final e in _objects.entries.toList()) {
      final o = e.value;
      if (o is PdfStream && o.dict['Type'] == const PdfName('ObjStm')) {
        final data = _decode(o);
        if (data == null) continue;
        final n = o.dict['N'], first = o.dict['First'];
        if (n is! int || first is! int) continue;
        final lx = _Lexer(data);
        final header = <int>[];
        for (var k = 0; k < n * 2; k++) {
          final v = lx.value();
          if (v is int) header.add(v);
        }
        for (var k = 0; k + 1 < header.length; k += 2) {
          final objNum = header[k], off = first + header[k + 1];
          if (off >= data.length || _objects.containsKey(objNum)) continue;
          _objects[objNum] = _Lexer(data, off).value();
          _inObjStm[objNum] = (e.key, k ~/ 2);
        }
      }
    }
  }

  static int _indexOf(Uint8List s, String needle, int from) {
    final n = needle.codeUnits;
    outer:
    for (var i = from; i <= s.length - n.length; i++) {
      for (var k = 0; k < n.length; k++) {
        if (s[i + k] != n[k]) continue outer;
      }
      return i;
    }
    return -1;
  }

  Object? _findCatalog() {
    for (final o in _objects.values) {
      if (o is Map && o['Type'] == const PdfName('Catalog')) return o;
    }
    return null;
  }

  Object? _resolve(Object? v, [int depth = 0]) {
    if (v is PdfRef && depth < 16) return _resolve(_objects[v.num], depth + 1);
    return v;
  }

  void _walk(Object? node, Map<String, Object?> inherited, List<PdfPageInfo> out, int depth) {
    if (node is! Map || depth > 32 || out.length > 5000) return;
    final inh = {
      ...inherited,
      for (final k in const ['MediaBox', 'CropBox', 'Resources', 'Rotate'])
        if (node.containsKey(k)) k: node[k],
    };
    final type = node['Type'];
    final kids = _resolve(node['Kids']);
    if (type == const PdfName('Pages') || (type == null && kids is List)) {
      if (kids is List) {
        for (final k in kids) {
          _walk(_resolve(k), inh, out, depth + 1);
        }
      }
      return;
    }
    out.add(_page(node, inh));
  }

  PdfPageInfo _page(Map node, Map<String, Object?> inh) {
    var size = const Size(595, 842);
    final box = _resolve(inh['CropBox']) ?? _resolve(inh['MediaBox']);
    if (box is List && box.length == 4 && box.every((v) => _resolve(v) is num)) {
      final b = box.map((v) => (_resolve(v) as num).toDouble()).toList();
      size = Size((b[2] - b[0]).abs(), (b[3] - b[1]).abs());
    }
    final rot = _resolve(inh['Rotate']);
    if (rot is int && (rot % 180).abs() == 90) size = Size(size.height, size.width);
    var text = '';
    if (!encrypted) {
      try {
        text = _pageText(node, _resolve(inh['Resources']));
      } catch (_) {}
    }
    return PdfPageInfo(size, text);
  }

  Uint8List? _decode(PdfStream st) {
    final f = _resolve(st.dict['Filter']);
    final filters = f is List ? f.map(_resolve).toList() : [?f];
    var data = st.raw;
    for (final fl in filters) {
      if (fl == const PdfName('FlateDecode')) {
        try {
          data = Uint8List.fromList(ZLibCodec().decode(data));
        } catch (_) {
          try {
            data = Uint8List.fromList(ZLibCodec(raw: true).decode(data));
          } catch (_) {
            return null;
          }
        }
      } else {
        return null; // unsupported filter (image codecs etc.)
      }
    }
    return data;
  }

  final Map<int, _FontMap> _fontCache = {};

  _FontMap _font(Object? ref) {
    final key = ref is PdfRef ? ref.num : -1;
    final cached = _fontCache[key];
    if (cached != null) return cached;
    final font = _resolve(ref);
    final map = _FontMap();
    if (font is Map) {
      final enc = _resolve(font['Encoding']);
      if (enc == const PdfName('Identity-H') || enc == const PdfName('Identity-V')) map.twoByte = true;
      final tu = _resolve(font['ToUnicode']);
      if (tu is PdfStream) {
        final data = _decode(tu);
        if (data != null) map.parseCMap(data);
      }
    }
    if (key >= 0) _fontCache[key] = map;
    return map;
  }

  String _pageText(Map node, Object? resources) {
    final contents = _resolve(node['Contents']);
    final parts = <Uint8List>[];
    for (final c in contents is List ? contents : [contents]) {
      final st = _resolve(c);
      if (st is PdfStream) {
        final d = _decode(st);
        if (d != null) parts.add(d);
      }
    }
    if (parts.isEmpty) return '';
    final all = Uint8List.fromList([for (final p in parts) ...p, 0x0A]);
    final fonts = resources is Map ? _resolve(resources['Font']) : null;
    var font = _FontMap();
    final out = StringBuffer();
    final operands = <Object?>[];
    final lx = _Lexer(all);
    var guard = 0;
    while (lx.i < all.length && guard++ < 2000000) {
      final v = lx.value();
      if (v is String && v != ']' && v != '>' && v != ')') {
        switch (v) {
          case 'Tf':
            if (operands.length >= 2 && operands[operands.length - 2] is PdfName && fonts is Map) {
              font = _font(fonts[(operands[operands.length - 2] as PdfName).name]);
            }
          case 'Tj':
          case "'":
          case '"':
            if (v != 'Tj') out.write('\n');
            if (operands.isNotEmpty && operands.last is PdfString) out.write(font.decode((operands.last as PdfString).bytes));
          case 'TJ':
            final arr = operands.isNotEmpty ? operands.last : null;
            if (arr is List) {
              for (final e in arr) {
                if (e is PdfString) {
                  out.write(font.decode(e.bytes));
                } else if (e is num && e < -180) {
                  out.write(' ');
                }
              }
            }
          case 'T*':
            out.write('\n');
          case 'Td':
          case 'TD':
            if (operands.length >= 2 && operands.last is num && (operands.last as num).abs() > 0.1) {
              out.write('\n');
            } else {
              out.write(' ');
            }
          case 'Tm':
          case 'ET':
            out.write(' ');
          case 'BI':
            // Skip inline image data up to EI.
            final ei = _indexOf(all, 'EI', lx.i);
            lx.i = ei < 0 ? all.length : ei + 2;
        }
        operands.clear();
      } else {
        operands.add(v);
        if (operands.length > 64) operands.removeAt(0);
      }
    }
    return out.toString().replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r'\n\s*\n+'), '\n').trim();
  }
}

class _FontMap {
  bool twoByte = false;
  final Map<int, String> map = {};

  void parseCMap(Uint8List data) {
    final lx = _Lexer(data);
    final ops = <Object?>[];
    var mode = '';
    while (lx.i < data.length) {
      final v = lx.value();
      if (v == 'beginbfchar' || v == 'beginbfrange' || v == 'begincodespacerange') {
        mode = v as String;
        ops.clear();
      } else if (v == 'endbfchar') {
        for (var k = 0; k + 1 < ops.length; k += 2) {
          final src = ops[k], dst = ops[k + 1];
          if (src is PdfString && dst is PdfString) {
            if (src.bytes.length == 2) twoByte = true;
            map[_code(src.bytes)] = _utf16(dst.bytes);
          }
        }
        mode = '';
      } else if (v == 'endbfrange') {
        for (var k = 0; k + 2 < ops.length; k += 3) {
          final lo = ops[k], hi = ops[k + 1], dst = ops[k + 2];
          if (lo is! PdfString || hi is! PdfString) continue;
          if (lo.bytes.length == 2) twoByte = true;
          final a = _code(lo.bytes), b = math.min(_code(hi.bytes), _code(lo.bytes) + 0xFFFF);
          if (dst is PdfString) {
            final base = _utf16(dst.bytes).runes.toList();
            for (var c = a; c <= b; c++) {
              if (base.isEmpty) break;
              map[c] = String.fromCharCodes([...base.sublist(0, base.length - 1), base.last + (c - a)]);
            }
          } else if (dst is List) {
            for (var c = a; c <= b && c - a < dst.length; c++) {
              final d = dst[c - a];
              if (d is PdfString) map[c] = _utf16(d.bytes);
            }
          }
        }
        mode = '';
      } else if (v == 'endcodespacerange') {
        for (final o in ops) {
          if (o is PdfString && o.bytes.length == 2) twoByte = true;
        }
        mode = '';
      } else if (mode.isNotEmpty) {
        ops.add(v);
      }
    }
  }

  static int _code(List<int> b) => b.fold(0, (v, x) => (v << 8) | x);

  static String _utf16(List<int> b) {
    final units = <int>[];
    for (var i = 0; i + 1 < b.length; i += 2) {
      units.add((b[i] << 8) | b[i + 1]);
    }
    if (b.length.isOdd) units.add(b.last);
    return String.fromCharCodes(units);
  }

  String decode(List<int> bytes) {
    final out = StringBuffer();
    if (twoByte) {
      for (var i = 0; i + 1 < bytes.length; i += 2) {
        final code = (bytes[i] << 8) | bytes[i + 1];
        out.write(map[code] ?? '');
      }
    } else {
      for (final b in bytes) {
        out.write(map[b] ?? (b >= 0x20 ? String.fromCharCode(b) : ''));
      }
    }
    return out.toString();
  }
}
