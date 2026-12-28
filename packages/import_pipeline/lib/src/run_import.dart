import 'dart:convert';
import 'dart:typed_data';

import 'package:genkit/genkit.dart';

import 'catalog.dart';
import 'file_check.dart';
import 'normalize.dart';
import 'pdf_text.dart';
import 'pr_prompt.dart';
import 'prompt.dart';

/// One file to read, in the order the lifter picked it.
class ImportFile {
  const ImportFile(this.bytes, {this.name});

  final Uint8List bytes;

  /// For messages only; the type always comes from [bytes].
  final String? name;
}

/// Why a set of files can't be imported.
enum ImportFileProblem {
  none,
  notAccepted,
  heic,
  tooLarge,
  tooLargeInTotal,
  tooMany,
  mixed,
  encrypted,
  tooManyPages,
}

class ImportFileRejected implements Exception {
  const ImportFileRejected(this.problem, {this.file});

  final ImportFileProblem problem;

  /// The file at fault, when one is.
  final ImportFile? file;

  @override
  String toString() => 'ImportFileRejected(${problem.name}${file?.name == null ? '' : ', ${file!.name}'})';
}

/// The files' verified types, in order. Throws [ImportFileRejected] for
/// anything [limits] or the providers won't take. Reads only the files'
/// leading bytes and markers, never parses them: they're untrusted.
List<ImportFileType> checkImportFiles(List<ImportFile> files, ImportFileLimits limits) {
  if (files.isEmpty) throw const ImportFileRejected(ImportFileProblem.none);
  final types = <ImportFileType>[];
  var total = 0;
  var pages = 0;
  for (final f in files) {
    final type = detectImportFileType(f.bytes);
    if (type == null) {
      throw ImportFileRejected(isHeic(f.bytes) ? ImportFileProblem.heic : ImportFileProblem.notAccepted, file: f);
    }
    final limit = type.isImage ? limits.maxImageBytes : limits.maxPdfBytes;
    if (f.bytes.length > limit) throw ImportFileRejected(ImportFileProblem.tooLarge, file: f);
    total += f.bytes.length;
    if (type == ImportFileType.pdf) {
      if (isEncryptedPdf(f.bytes)) throw ImportFileRejected(ImportFileProblem.encrypted, file: f);
      // A PDF whose pages can't be counted is allowed: an over-long file only
      // costs the lifter a cut-off result.
      pages += countPdfPages(f.bytes) ?? 1;
    }
    types.add(type);
  }
  final pdfs = types.where((t) => t == ImportFileType.pdf).length;
  if (pdfs > 0 && pdfs < types.length) throw const ImportFileRejected(ImportFileProblem.mixed);
  if (pdfs == 0 && types.length > limits.maxImages) throw const ImportFileRejected(ImportFileProblem.tooMany);
  if (pdfs > 0 && pages > limits.maxPdfPages) throw const ImportFileRejected(ImportFileProblem.tooManyPages);
  if (total > limits.maxTotalBytes) throw const ImportFileRejected(ImportFileProblem.tooLargeInTotal);
  return types;
}

/// The files as prompt parts, with a label before each one when there are
/// several. The label makes the order explicit rather than implied by
/// position, which matters when a week continues onto the next page or file.
/// Images are "Page N:"; PDFs are "File N:", because each is a document with
/// its own pages. An import is all images or all PDFs.
List<Part> labelImportFiles(List<ImportFile> files, List<ImportFileType> types) {
  MediaPart media(int i) => MediaPart(
    media: Media(url: 'data:${types[i].contentType};base64,${base64Encode(files[i].bytes)}', contentType: types[i].contentType),
  );
  if (files.length < 2) return [for (var i = 0; i < files.length; i++) media(i)];
  return [
    for (var i = 0; i < files.length; i++) ...[
      TextPart(text: '${types[i] == ImportFileType.pdf ? 'File' : 'Page'} ${i + 1}:'),
      media(i),
    ],
  ];
}

/// The output cap. A dense 10-page program used about 17,600 tokens on the
/// hosted path (Claude Sonnet).
const kImportMaxOutputTokens = 20000;

/// Each plugin's name for the output cap, by model namespace. OpenAI's
/// reasoning models count their reasoning against it, so they get more room.
/// [maxOutput] lowers the cap for a call that writes little (the plan).
Map<String, Object?> importConfigFor(String modelName, {int? maxOutput}) {
  final cap = maxOutput ?? kImportMaxOutputTokens;
  return switch (modelName.split('/').first) {
    'anthropic' => {'maxTokens': cap},
    'openai' => {'maxTokens': cap * 2},
    'googleai' || 'vertexai' => {'maxOutputTokens': cap},
    _ => {'maxOutputTokens': cap},
  };
}

/// What one import run produced.
sealed class ImportRunOutcome {
  const ImportRunOutcome({this.usage});

  final GenerationUsage? usage;
}

/// A result to review: store [result] with its [detectedType].
class ImportRunOk extends ImportRunOutcome {
  const ImportRunOk(this.result, this.detectedType, {super.usage});

  final Json result;
  final ImportType detectedType;
}

/// The files have no training content, or no PRs when asked for those.
class ImportRunNoWorkout extends ImportRunOutcome {
  const ImportRunNoWorkout({super.usage});
}

/// The model's reply wasn't a result.
class ImportRunInvalidOutput extends ImportRunOutcome {
  const ImportRunInvalidOutput({super.usage});
}

/// The reply hit the output cap: too much for one import.
class ImportRunCutOff extends ImportRunOutcome {
  const ImportRunCutOff({super.usage});
}

/// PDF text past this many characters is too much for one reply: the
/// 20-week program in #245 had about 14,600 and overflowed the cap, so this
/// leaves room for wave sets and long exercise names. Such files are read in
/// parts from the start rather than after a reply runs out.
const kDenseImportTextChars = 8000;

/// The PDF text in [files], added up, or null when none of them has any that
/// [estimatePdfTextChars] can find (images, scans).
int? importTextChars(List<ImportFile> files) {
  int? total;
  for (final f in files) {
    if (detectImportFileType(f.bytes) != ImportFileType.pdf) continue;
    final n = estimatePdfTextChars(f.bytes);
    if (n != null) total = (total ?? 0) + n;
  }
  return total;
}

/// Whether [files] hold more text than one reply has room for.
bool isDenseImport(List<ImportFile> files) => (importTextChars(files) ?? 0) > kDenseImportTextChars;

/// Roughly what one exercise line costs in reply tokens, wave sets and the
/// match fields included. Only sizes the parts; a part that still runs out
/// is split again.
const _tokensPerExercise = 60;

/// What one part aims to fill, well under [kImportMaxOutputTokens] since the
/// count of exercises is the model's estimate.
const _partTokenBudget = 10000;

/// The most model calls one import makes, the plan included.
const kMaxImportCalls = 12;

/// How many parts are read at once. More would finish sooner but meet the
/// providers' per-minute limits on smaller accounts.
const _partsAtOnce = 2;

/// Reads [files] with the model named [modelName] (`anthropic/claude-…`) and
/// normalizes the reply against [catalog].
///
/// A program too long for one reply is read in parts: a short planning call
/// counts its weeks, each part transcribes a run of weeks, and the parts are
/// joined before normalizing, so the result is the same as one reply's. It
/// reads in parts from the start when the PDFs' text is dense
/// ([isDenseImport]), and otherwise after a single reply runs out (images,
/// whose density can't be told beforehand). A part that runs out is split in
/// two; a single week that does is [ImportRunCutOff]. PRs are always read in
/// one reply.
///
/// Throws [ImportFileRejected] before any model call when the files don't
/// fit the provider. A failed model call is rethrown as the provider's
/// [GenkitException] (Genkit returns it as a failed result rather than
/// throwing), for the caller to turn into a message; [use] adds middleware
/// such as retries.
Future<ImportRunOutcome> runImport(
  Genkit ai, {
  required String modelName,
  required List<ImportFile> files,
  required List<CatalogExercise> catalog,
  ImportType? requestedType,
  List<GenerateMiddlewareRef>? use,
  CancellationToken? cancel,
}) async {
  final types = checkImportFiles(files, importFileLimitsFor(modelName));
  final reader = _Reader(ai, modelName, labelImportFiles(files, types), catalog, requestedType, use, cancel);
  if (requestedType == ImportType.prs) {
    // A list, not weeks, so there's nothing to read in parts by.
    final result = await reader.generate(kPrImportSystemPrompt, buildPrImportUserPrompt(catalogLines(catalog)));
    return interpretImportReply(result, catalog, requestedType);
  }
  final dense = requestedType != ImportType.workout && isDenseImport(files);
  if (!dense) {
    final result = await reader.generate(kImportSystemPrompt, reader.userPrompt());
    final outcome = interpretImportReply(result, catalog, requestedType);
    if (outcome is! ImportRunCutOff || requestedType == ImportType.workout) return outcome;
  }
  return reader.readInParts(cutOffAlready: !dense);
}

/// One import's model calls, and the usage they add up to.
class _Reader {
  _Reader(this.ai, this.modelName, this.fileParts, this.catalog, this.requestedType, this.use, this.cancel);

  final Genkit ai;
  final String modelName;
  final List<Part> fileParts;
  final List<CatalogExercise> catalog;
  final ImportType? requestedType;
  final List<GenerateMiddlewareRef>? use;
  final CancellationToken? cancel;

  var _calls = 0;
  var _inputTokens = 0;
  var _outputTokens = 0;
  var _hasUsage = false;

  GenerationUsage? get usage =>
      _hasUsage ? GenerationUsage(inputTokens: _inputTokens, outputTokens: _outputTokens) : null;

  String userPrompt([String extra = '']) =>
      buildImportUserPrompt(catalogLines(catalog), requestedType) + (extra.isEmpty ? '' : '\n\n$extra');

  Future<GenerateResult<dynamic>> generate(String system, String prompt, {int? maxOutput}) async {
    _calls++;
    final result = await ai.generate<dynamic, dynamic>(
      model: modelRef(modelName),
      system: system,
      promptParts: [...fileParts, TextPart(text: prompt)],
      config: importConfigFor(modelName, maxOutput: maxOutput),
      use: use,
      cancel: cancel,
    );
    if (result.usage case final u?) {
      _hasUsage = true;
      _inputTokens += u.inputTokens ?? 0;
      _outputTokens += u.outputTokens ?? 0;
    }
    return result;
  }

  Future<ImportRunOutcome> readInParts({required bool cutOffAlready}) async {
    final plan = await _plan();
    if (plan == null || plan.weeks < 2) {
      if (cutOffAlready) return ImportRunCutOff(usage: usage);
      // Dense, but not a program in weeks: one reply is all there is to try.
      final result = await generate(kImportSystemPrompt, userPrompt());
      return _withUsage(interpretImportReply(result, catalog, requestedType));
    }
    final perWeek = plan.exercises == null ? null : (plan.exercises! / plan.weeks) * _tokensPerExercise;
    final weeksPerPart = perWeek == null || perWeek <= 0 ? 4 : (_partTokenBudget / perWeek).floor().clamp(1, plan.weeks);
    final pending = [
      for (var first = 1; first <= plan.weeks; first += weeksPerPart)
        (first: first, last: (first + weeksPerPart - 1).clamp(1, plan.weeks)),
    ];
    final replies = <int, Json>{};
    try {
      while (pending.isNotEmpty) {
        final batch = [for (var i = 0; i < _partsAtOnce && pending.isNotEmpty; i++) pending.removeAt(0)];
        // Parts that keep running out would otherwise split down to a call per
        // week: past the cap, the program is too big to import this way.
        if (_calls + batch.length > kMaxImportCalls) return ImportRunCutOff(usage: usage);
        final results = await Future.wait([for (final range in batch) _readPart(range.first, range.last)]);
        for (var i = 0; i < batch.length; i++) {
          switch (results[i]) {
            case final Json reply:
              replies[batch[i].first] = reply;
            case null:
              // Ran out: split it, and read the halves next.
              final (:first, :last) = batch[i];
              if (first == last) return ImportRunCutOff(usage: usage);
              final middle = (first + last) ~/ 2;
              pending.insertAll(0, [(first: first, last: middle), (first: middle + 1, last: last)]);
          }
        }
      }
    } on _PartUnreadable {
      return ImportRunInvalidOutput(usage: usage);
    }
    final ordered = [for (final first in replies.keys.toList()..sort()) replies[first]!];
    final merged = joinImportParts(ordered);
    return _withUsage(switch (normalizeImportResult(merged, catalog, requestedType)) {
      NormalizeOk(:final result, :final detectedType) => ImportRunOk(result, detectedType),
      NormalizeNoWorkout() => const ImportRunNoWorkout(),
      NormalizeInvalid() => const ImportRunInvalidOutput(),
    });
  }

  ImportRunOutcome _withUsage(ImportRunOutcome o) => switch (o) {
    ImportRunOk(:final result, :final detectedType) => ImportRunOk(result, detectedType, usage: usage),
    ImportRunNoWorkout() => ImportRunNoWorkout(usage: usage),
    ImportRunInvalidOutput() => ImportRunInvalidOutput(usage: usage),
    ImportRunCutOff() => ImportRunCutOff(usage: usage),
  };

  /// How many weeks the program has, and roughly how many exercise lines.
  Future<({int weeks, int? exercises})?> _plan() async {
    final result = await generate(kImportPlanPrompt, buildImportPlanPrompt(requestedType), maxOutput: 300);
    if (_cutOff(result)) return null;
    final json = parseModelJson(result.text);
    if (json is! Map) return null;
    if (json['type'] == 'none' || json['type'] == 'workout') return null;
    final weeks = json['weeks'];
    final exercises = json['exercises'];
    if (weeks is! num || weeks < 1 || weeks > 104) return null;
    return (weeks: weeks.round(), exercises: exercises is num && exercises > 0 ? exercises.round() : null);
  }

  /// Weeks [first] to [last]: the reply, or null when it ran out.
  Future<Json?> _readPart(int first, int last) async {
    final result = await generate(kImportSystemPrompt, userPrompt(importPartInstructions(first, last)));
    if (_cutOff(result)) return null;
    final json = parseModelJson(result.text);
    if (json is! Map) throw const _PartUnreadable();
    return json.cast<String, Object?>();
  }
}

class _PartUnreadable implements Exception {
  const _PartUnreadable();
}

/// Whether [result] ran out of room. Throws for a failed or refused call, as
/// [interpretImportReply] does.
bool _cutOff(GenerateResult<dynamic> result) {
  switch (result.finishReason) {
    case FinishReason.failed || FinishReason.aborted:
      final cause = result.cause;
      if (cause is GenkitException) throw cause;
      throw GenkitException(
        result.finishMessage ?? 'generation failed',
        status: StatusCode.fromWireName(result.error?.status ?? ''),
        cause: cause,
      );
    case FinishReason.blocked:
      throw GenkitException(result.finishMessage ?? 'the model declined', status: StatusCode.permissionDenied);
    case FinishReason.length:
      return true;
    default:
      return false;
  }
}

/// The parts' replies, in week order, as one reply: the first part's title
/// and description, every part's weeks and unstructured content in order,
/// and handwritten when any part saw handwriting.
Json joinImportParts(List<Json> parts) {
  if (parts.isEmpty) return {'type': 'program', 'weeks': <Object?>[]};
  final first = parts.first;
  return {
    'type': 'program',
    'title': ?first['title'],
    'description': ?first['description'],
    'descriptionGenerated': ?first['descriptionGenerated'],
    if (parts.any((p) => p['handwritten'] == true)) 'handwritten': true,
    'weeks': [for (final p in parts) ...(p['weeks'] is List ? p['weeks'] as List : const [])],
    'unstructured': [for (final p in parts) ...(p['unstructured'] is List ? p['unstructured'] as List : const [])],
  };
}

/// Turns a finished generation into an outcome. Split from [runImport] so a
/// caller that makes the model call itself can still use it.
ImportRunOutcome interpretImportReply(
  GenerateResult<dynamic> result,
  List<CatalogExercise> catalog, [
  ImportType? requestedType,
]) {
  final usage = result.usage;
  if (_cutOff(result)) return ImportRunCutOff(usage: usage);
  return switch (normalizeImportResult(parseModelJson(result.text), catalog, requestedType)) {
    NormalizeOk(:final result, :final detectedType) => ImportRunOk(result, detectedType, usage: usage),
    NormalizeNoWorkout() => ImportRunNoWorkout(usage: usage),
    NormalizeInvalid() => ImportRunInvalidOutput(usage: usage),
  };
}
