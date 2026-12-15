import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZLibDecoder;

/// How many characters of text a PDF shows, roughly, or null when it shows
/// none that can be found: a scan, or a file this simple reader can't follow.
///
/// Reads each page content stream (`BT` … `ET`), undoing the usual filters
/// (FlateDecode, ASCII85Decode, ASCIIHexDecode), and counts the characters in
/// its text strings. It's an estimate of how much the model will have to
/// write back, not a text extractor: spacing, encodings and order are ignored.
/// The file is untrusted, so each stream's output is capped, and anything that
/// doesn't decode is skipped.
int? estimatePdfTextChars(Uint8List bytes) {
  final text = latin1.decode(bytes, allowInvalid: true);
  var total = 0;
  var found = false;
  var from = 0;
  while (true) {
    final at = text.indexOf(_streamStart, from);
    if (at < 0) break;
    final dataStart = _streamStart.matchAsPrefix(text, at)!.end;
    final dataEnd = text.indexOf('endstream', dataStart);
    if (dataEnd < 0) break;
    final objStart = text.lastIndexOf(' obj', at);
    final dict = text.substring(objStart < from ? from : objStart, at);
    from = dataEnd + 'endstream'.length;
    if (dict.contains('/Image') || dict.contains('/Length1') || dict.contains('/FontFile')) continue;
    // The line break before "endstream" isn't part of the data.
    var dataStop = dataEnd;
    if (dataStop > dataStart && text[dataStop - 1] == '\n') dataStop--;
    if (dataStop > dataStart && text[dataStop - 1] == '\r') dataStop--;
    final decoded = _decode(Uint8List.sublistView(bytes, dataStart, dataStop), dict);
    if (decoded == null) continue;
    final content = latin1.decode(decoded, allowInvalid: true);
    if (!_textBlock.hasMatch(content)) continue;
    found = true;
    total += _textChars(content);
  }
  return found ? total : null;
}

/// A content stream bigger than this decoded is left uncounted: no page of a
/// training program is near it, and a hostile file can't make us inflate more.
const _maxStreamBytes = 8 * 1024 * 1024;

final _streamStart = RegExp(r'stream\r?\n');
final _textBlock = RegExp(r'\bBT\b[\s\S]*?\bET\b');
final _literal = RegExp(r'\(((?:\\.|[^\\)])*)\)\s*(?:Tj|TJ|\x27|")|\[((?:[^\]])*)\]\s*TJ');
final _literalPart = RegExp(r'\(((?:\\.|[^\\)])*)\)');
final _hexPart = RegExp(r'<([0-9A-Fa-f\s]*)>');

int _textChars(String content) {
  var n = 0;
  for (final block in _textBlock.allMatches(content)) {
    for (final m in _literal.allMatches(block[0]!)) {
      if (m[1] != null) {
        n += _unescapedLength(m[1]!);
      } else {
        final array = m[2]!;
        for (final p in _literalPart.allMatches(array)) {
          n += _unescapedLength(p[1]!);
        }
        for (final h in _hexPart.allMatches(array)) {
          n += h[1]!.replaceAll(RegExp(r'\s'), '').length ~/ 2;
        }
      }
    }
    // Hex strings shown on their own: <0041> Tj.
    for (final h in RegExp(r'<([0-9A-Fa-f\s]+)>\s*Tj').allMatches(block[0]!)) {
      n += h[1]!.replaceAll(RegExp(r'\s'), '').length ~/ 2;
    }
  }
  return n;
}

/// A literal string's length with its escapes counted as one character.
int _unescapedLength(String s) => s.replaceAll(RegExp(r'\\(?:[0-7]{1,3}|.)'), 'x').length;

Uint8List? _decode(Uint8List data, String dict) {
  final filters = RegExp(r'/(FlateDecode|Fl|ASCII85Decode|A85|ASCIIHexDecode|AHx|[A-Za-z0-9]+Decode)\b')
      .allMatches(dict.substring(dict.lastIndexOf('/Filter') < 0 ? dict.length : dict.lastIndexOf('/Filter')))
      .map((m) => m[1]!)
      .toList();
  var out = data;
  for (final f in filters) {
    final next = switch (f) {
      'FlateDecode' || 'Fl' => _inflate(out),
      'ASCII85Decode' || 'A85' => _ascii85(out),
      'ASCIIHexDecode' || 'AHx' => _asciiHex(out),
      _ => null,
    };
    if (next == null) return null;
    out = next;
  }
  return out;
}

Uint8List? _inflate(Uint8List data) {
  try {
    final out = const ZLibDecoder().decodeBytes(data, maxOutputSize: _maxStreamBytes, throwOnError: true);
    return out.length >= _maxStreamBytes ? null : out;
  } catch (_) {
    return null;
  }
}

Uint8List? _ascii85(Uint8List data) {
  final out = BytesBuilder(copy: false);
  final group = <int>[];
  for (final c in data) {
    if (c == 0x7e) break; // "~>" ends the data.
    if (c <= 0x20) continue;
    if (c == 0x7a && group.isEmpty) {
      out.add(const [0, 0, 0, 0]); // "z" is four zero bytes.
      continue;
    }
    if (c < 0x21 || c > 0x75) return null;
    group.add(c - 0x21);
    if (group.length == 5) {
      out.add(_ascii85Group(group, 4));
      group.clear();
    }
  }
  if (group.length == 1) return null;
  if (group.isNotEmpty) {
    final n = group.length - 1;
    while (group.length < 5) {
      group.add(84);
    }
    out.add(_ascii85Group(group, n));
  }
  return out.takeBytes();
}

List<int> _ascii85Group(List<int> g, int count) {
  var value = 0;
  for (final d in g) {
    value = value * 85 + d;
  }
  return [(value >> 24) & 0xff, (value >> 16) & 0xff, (value >> 8) & 0xff, value & 0xff].sublist(0, count);
}

Uint8List? _asciiHex(Uint8List data) {
  final digits = latin1.decode(data, allowInvalid: true).split('>').first.replaceAll(RegExp(r'\s'), '');
  if (!RegExp(r'^[0-9A-Fa-f]*$').hasMatch(digits)) return null;
  final padded = digits.length.isOdd ? '${digits}0' : digits;
  return Uint8List.fromList([
    for (var i = 0; i < padded.length; i += 2) int.parse(padded.substring(i, i + 2), radix: 16),
  ]);
}
