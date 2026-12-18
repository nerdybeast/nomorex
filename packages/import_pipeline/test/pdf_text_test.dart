import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZLibEncoder;
import 'package:import_pipeline/import_pipeline.dart';
import 'package:test/test.dart';

Uint8List pdfWith(List<(String dict, List<int> data)> streams) {
  final out = BytesBuilder()..add(latin1.encode('%PDF-1.4\n'));
  for (var i = 0; i < streams.length; i++) {
    out
      ..add(latin1.encode('${i + 1} 0 obj\n<< ${streams[i].$1} /Length ${streams[i].$2.length} >>\nstream\n'))
      ..add(streams[i].$2)
      ..add(latin1.encode('\nendstream\nendobj\n'));
  }
  return out.takeBytes();
}

/// ASCII85 as ReportLab writes it, ending "~>".
List<int> ascii85(List<int> bytes) {
  final out = StringBuffer();
  for (var i = 0; i < bytes.length; i += 4) {
    final chunk = [...bytes.sublist(i, (i + 4).clamp(0, bytes.length))];
    final n = chunk.length;
    while (chunk.length < 4) {
      chunk.add(0);
    }
    var value = (chunk[0] << 24) | (chunk[1] << 16) | (chunk[2] << 8) | chunk[3];
    final digits = List.filled(5, 0);
    for (var d = 4; d >= 0; d--) {
      digits[d] = value % 85;
      value ~/= 85;
    }
    out.write(String.fromCharCodes([for (final d in digits.take(n + 1)) d + 33]));
  }
  return latin1.encode('$out~>');
}

void main() {
  const content = 'BT /F1 9 Tf (1. Log Clean and Press: 4x8 @ 70%) Tj [(Front) -250 (Squats)] TJ <4142> Tj ET';

  test('counts the text a page shows', () {
    expect(estimatePdfTextChars(pdfWith([('', latin1.encode(content))])), 33 + 11 + 2);
  });

  test('undoes Flate and ASCII85, as ReportLab writes them', () {
    final flate = const ZLibEncoder().encode(latin1.encode(content));
    expect(estimatePdfTextChars(pdfWith([('/Filter /FlateDecode', flate)])), 46);
    expect(estimatePdfTextChars(pdfWith([('/Filter [ /ASCII85Decode /FlateDecode ]', ascii85(flate))])), 46);
  });

  test('a scan or a file it cannot read has no estimate', () {
    expect(estimatePdfTextChars(pdfWith([('/Subtype /Image /Filter /DCTDecode', [0xff, 0xd8, 1, 2])])), isNull);
    expect(estimatePdfTextChars(pdfWith([('/Filter /FlateDecode', [1, 2, 3])])), isNull);
    expect(estimatePdfTextChars(latin1.encode('%PDF-1.4\n')), isNull);
  });

  test('isDenseImport adds up the text of every PDF', () {
    ImportFile page(int chars) =>
        ImportFile(pdfWith([('', latin1.encode('BT (${'x' * chars}) Tj ET'))]));
    expect(isDenseImport([page(kDenseImportTextChars)]), isFalse);
    expect(isDenseImport([page(kDenseImportTextChars ~/ 2), page(kDenseImportTextChars ~/ 2 + 1)]), isTrue);
  });
}
