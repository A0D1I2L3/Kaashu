import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:mobile_ocr/mobile_ocr.dart';
import 'package:path_provider/path_provider.dart';

/// A single recognized word/symbol with its position and confidence.
class UpiOcrElement {
  const UpiOcrElement({
    required this.text,
    required this.boundingBox,
    this.confidence,
    this.cornerPoints = const [],
  });

  final String text;

  /// Position in the ORIGINAL screenshot coordinate space.
  final ui.Rect boundingBox;

  /// Confidence in [0, 1] when provided by the engine.
  final double? confidence;

  /// Four corners of the recognized element, in original image coordinates.
  final List<math.Point<int>> cornerPoints;

  @override
  String toString() =>
      "UpiOcrElement('$text', $boundingBox, confidence=$confidence)";
}

/// A recognized line of text; groups [UpiOcrElement]s that belong together.
class UpiOcrLine {
  const UpiOcrLine({
    required this.text,
    required this.boundingBox,
    this.confidence,
    this.elements = const [],
  });

  final String text;
  final ui.Rect boundingBox;
  final double? confidence;
  final List<UpiOcrElement> elements;

  UpiOcrElement? findElementContaining(String substring) {
    for (final element in elements) {
      if (element.text.toLowerCase().contains(substring.toLowerCase())) {
        return element;
      }
    }
    return null;
  }

  @override
  String toString() =>
      "UpiOcrLine('$text', $boundingBox, confidence=$confidence)";
}

/// A block of text (usually a paragraph) composed of [UpiOcrLine]s.
class UpiOcrBlock {
  const UpiOcrBlock({
    required this.text,
    required this.boundingBox,
    this.lines = const [],
  });

  final String text;
  final ui.Rect boundingBox;
  final List<UpiOcrLine> lines;

  @override
  String toString() => "UpiOcrBlock('$text', $boundingBox)";
}

/// Structured OCR result: complete raw text plus positional data. Downstream
/// parsers should use [allLines]/[allElements] and their bounding boxes to
/// relate labels to values (e.g. "Amount" directly above "₹1,250") instead of
/// treating the screenshot as a flat text blob.
class UpiOcrResult {
  const UpiOcrResult({
    required this.rawText,
    required this.blocks,
    required this.sourcePath,
    this.preprocessedPath,
    this.adjustments = const [],
    this.scaleApplied = 1,
  });

  /// Complete recognized text, preserving order (use for text parsers).
  final String rawText;

  final List<UpiOcrBlock> blocks;

  /// Original image the screenshot was taken from.
  final String sourcePath;

  /// Preprocessed image that was actually sent to the OCR engine.
  final String? preprocessedPath;

  /// Which preprocessing steps were applied (for debugging).
  final List<String> adjustments;

  /// Factor the image was resized by before OCR.
  final double scaleApplied;

  /// Every line, ordered top-to-bottom then left-to-right.
  List<UpiOcrLine> get allLines {
    final lines = <UpiOcrLine>[];
    for (final block in blocks) {
      lines.addAll(block.lines);
    }
    lines.sort((a, b) {
      final topDiff = a.boundingBox.top.compareTo(b.boundingBox.top);
      return topDiff != 0 ? topDiff : a.boundingBox.left.compareTo(b.boundingBox.left);
    });
    return lines;
  }

  /// Every element, ordered top-to-bottom then left-to-right.
  List<UpiOcrElement> get allElements {
    final elements = <UpiOcrElement>[];
    for (final line in allLines) {
      elements.addAll(line.elements);
    }
    return elements;
  }

  /// First line (in reading order) whose text contains [substring].
  UpiOcrLine? lineContaining(String substring) {
    for (final line in allLines) {
      if (line.text.toLowerCase().contains(substring.toLowerCase())) {
        return line;
      }
    }
    return null;
  }

  @override
  String toString() => "UpiOcrResult(blocks=${blocks.length}, "
      "lines=${allLines.length}, text='${rawText.trim()}'...)";
}

/// Raised when OCR cannot be completed; [message] is an i18n key or message.
class UpiOcrException implements Exception {
  const UpiOcrException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => "UpiOcrException($message)";
}

/// Maps the mobile_ocr (PP-OCR v5) [TextBlock]s onto the structured
/// [UpiOcrResult], converting bounding boxes back into the original image's
/// coordinate space. The blocks arrive as individual text lines (detector
/// regions), so each becomes one [UpiOcrLine] with a single element.
UpiOcrResult mapTextDetectionResult(
  List<TextBlock> blocks, {
  required String sourcePath,
  String? preprocessedPath,
  List<String> adjustments = const [],
  double scaleApplied = 1,
}) {
  final coordScale = 1 / scaleApplied;
  final lines = <UpiOcrLine>[];
  for (final block in blocks) {
    final text = block.text.trim();
    if (text.isEmpty) continue;
    final cornerPoints = block.points
        .map((p) => math.Point<int>(
              (p.dx * coordScale).round(),
              (p.dy * coordScale).round(),
            ))
        .toList();
    final element = UpiOcrElement(
      text: text,
      boundingBox: _scaleRect(block.boundingBox, coordScale),
      confidence: block.confidence,
      cornerPoints: cornerPoints,
    );
    lines.add(
      UpiOcrLine(
        text: text,
        boundingBox: _scaleRect(block.boundingBox, coordScale),
        confidence: block.confidence,
        elements: [element],
      ),
    );
  }
  lines.sort(_compareTopLeft);
  final upiBlocks = <UpiOcrBlock>[
    for (final line in lines)
      UpiOcrBlock(
        text: line.text,
        boundingBox: line.boundingBox,
        lines: [line],
      ),
  ];
  return UpiOcrResult(
    rawText: lines.map((line) => line.text).join("\n"),
    blocks: upiBlocks,
    sourcePath: sourcePath,
    preprocessedPath: preprocessedPath,
    adjustments: adjustments,
    scaleApplied: scaleApplied,
  );
}

int _compareTopLeft(UpiOcrLine a, UpiOcrLine b) {
  final topDiff = a.boundingBox.top.compareTo(b.boundingBox.top);
  return topDiff != 0
      ? topDiff
      : a.boundingBox.left.compareTo(b.boundingBox.left);
}

ui.Rect _scaleRect(ui.Rect rect, double factor) {
  return ui.Rect.fromLTRB(
    rect.left * factor,
    rect.top * factor,
    rect.right * factor,
    rect.bottom * factor,
  );
}

/// mobile_ocr (PP-OCR v5) caches its ONNX models under
/// `<filesDir>/assets/mobile_ocr/` and validates them by SHA-256 before use.
/// These constants mirror the plugin's ModelManager so the bundled assets are
/// accepted as already-present and never re-downloaded.
const List<String> _upiOcrModelNames = [
  "det.onnx",
  "rec.onnx",
  "cls.onnx",
  "ppocrv5_dict.txt",
];
const String _upiOcrModelVersion = "pp-ocrv5-202410";
const String _upiOcrModelVersionFile = ".model_version";

Future<void>? _upiOcrModelInit;

/// Copies the bundled PP-OCR v5 models from the Flutter asset bundle into the
/// cache directory the plugin expects, then warms up the ONNX sessions. After
/// the first successful run this is a cheap no-op, so all OCR calls work
/// entirely offline with no downloads.
Future<void> ensureUpiOcrModels() {
  final existing = _upiOcrModelInit;
  if (existing != null) return existing;
  final future = _initUpiOcrModels();
  _upiOcrModelInit = future;
  future.catchError((Object _) {
    _upiOcrModelInit = null;
  });
  return future;
}

Future<void> _initUpiOcrModels() async {
  final cacheDir = Directory(
    '${(await getApplicationSupportDirectory()).path}'
    '${Platform.pathSeparator}assets'
    '${Platform.pathSeparator}mobile_ocr',
  );
  final versionFile =
      File('${cacheDir.path}${Platform.pathSeparator}$_upiOcrModelVersionFile');

  final versionMatches =
      versionFile.existsSync() &&
      versionFile.readAsStringSync().trim() == _upiOcrModelVersion;
  final allPresent = _upiOcrModelNames.every(
    (name) => File('${cacheDir.path}${Platform.pathSeparator}$name').existsSync(),
  );

  if (!versionMatches || !allPresent) {
    if (!cacheDir.existsSync()) {
      cacheDir.createSync(recursive: true);
    }
    for (final name in _upiOcrModelNames) {
      final data = await rootBundle.load('assets/ppocr/$name');
      final file = File('${cacheDir.path}${Platform.pathSeparator}$name');
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
    }
    await versionFile.writeAsString(_upiOcrModelVersion, flush: true);
  }

  await MobileOcr().prepareModels();
}

/// Most recently recognized screenshots, keyed by path + file stamp.
///
/// The share flow and a manual scan can both point at the same image (the
/// shared file stays in the cache directory), and the add-transaction screen
/// can re-scan while a previous request is still running. Reusing the result
/// makes those paths instant instead of running PP-OCR a second time.
const int _upiOcrCacheMaxEntries = 4;
final Map<String, UpiOcrResult> _upiOcrCache = <String, UpiOcrResult>{};
final Map<String, Future<UpiOcrResult>> _upiOcrInFlight =
    <String, Future<UpiOcrResult>>{};

String _upiOcrCacheKey(String imagePath) {
  final file = File(imagePath);
  if (!file.existsSync()) return imagePath;
  return '$imagePath|${file.lengthSync()}|'
      '${file.lastModifiedSync().microsecondsSinceEpoch}';
}

/// Runs the full OCR pipeline on a screenshot:
///
/// PP-OCR v5 (mobile_ocr) → structured result.
///
/// Dart-side preprocessing is intentionally skipped — the native plugin uses
/// Android's hardware-accelerated BitmapFactory with inSampleSize downsampling,
/// which is faster than Dart's `image` package decode + resize + PNG encode.
/// This eliminates a redundant decode/encode cycle (~1-2 s savings).
Future<UpiOcrResult> recognizeUpiScreenshot(String imagePath) {
  final key = _upiOcrCacheKey(imagePath);

  final cached = _upiOcrCache[key];
  if (cached != null) {
    // Refresh LRU position.
    _upiOcrCache.remove(key);
    _upiOcrCache[key] = cached;
    print("[UpiScan] OCR cache hit for $imagePath");
    return Future<UpiOcrResult>.value(cached);
  }

  final inFlight = _upiOcrInFlight[key];
  if (inFlight != null) return inFlight;

  final future = _recognizeUpiScreenshotUncached(imagePath).then((result) {
    _upiOcrCache[key] = result;
    while (_upiOcrCache.length > _upiOcrCacheMaxEntries) {
      _upiOcrCache.remove(_upiOcrCache.keys.first);
    }
    return result;
  }).whenComplete(() {
    _upiOcrInFlight.remove(key);
  });
  _upiOcrInFlight[key] = future;
  return future;
}

Future<UpiOcrResult> _recognizeUpiScreenshotUncached(String imagePath) async {
  final sw = Stopwatch()..start();

  try {
    await ensureUpiOcrModels();
    print("[UpiScan] ensureUpiOcrModels: ${sw.elapsedMilliseconds}ms");
    final modelReady = sw.elapsedMilliseconds;

    final result = await MobileOcr().detectText(
      imagePath: imagePath,
      includeAllConfidenceScores: true,
    );
    print("[UpiScan] detectText: ${sw.elapsedMilliseconds - modelReady}ms "
        "(total ${sw.elapsedMilliseconds}ms)");
    sw.stop();

    return mapTextDetectionResult(
      result.blocks,
      sourcePath: imagePath,
    );
  } on PlatformException catch (e) {
    throw UpiOcrException("upi-ocr-error", e);
  } on OcrException catch (e) {
    throw UpiOcrException("upi-ocr-error", e);
  }
}
