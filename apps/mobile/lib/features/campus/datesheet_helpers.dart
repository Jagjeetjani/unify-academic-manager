import 'package:portal_engine/portal_engine.dart';
import '../timetable/timetable_helpers.dart';

const _kExamAcronyms = <String>{
  'II',
  'III',
  'IV',
  'VI',
  'VII',
  'VIII',
  'AI',
  'ML',
  'DL',
  'OS',
  'DBMS',
  'OOP',
  'OOPS',
  'CBT',
  'SQL',
  'DSA',
  'IOT',
  'CN',
  'SE',
  'COA',
  'UI',
  'UX',
  'API',
  'HTML',
  'CSS',
  'PHP',
  'AWS',
  'NLP',
  'CV',
  'LAB',
};

const _kLowerConnectors = <String>{
  'of',
  'and',
  'in',
  'for',
  'to',
  'with',
  'on',
  'by',
  'at',
  'a',
  'an',
};

const _kStopwords = <String>{
  'of',
  'and',
  'in',
  'for',
  'to',
  'with',
  'the',
  'on',
  'by',
  'at',
  'a',
  'an',
  'lab',
  'ii',
  'iii',
  'iv',
};

const _kBoilerplateRejectKeywords = <String>[
  'pending documents',
  'document remarks',
  'migration certificate',
  'scholarship',
  'character certificate',
  'submit your documents',
  'verification of documents',
];

const _kExamContextKeywords = <String>[
  'exam',
  'est',
  'mst',
  'seating',
  'room',
  'venue',
  'reporting',
  'date sheet',
  'datesheet',
  'admit card',
  'hall ticket',
  'cbt',
];

/// Formats ALL CAPS CUIMS exam names into crisp Title Case while preserving
/// academic acronyms (`II`, `III`, `AI`, `ML`, `OS`, `DBMS`, `OOP`, `CBT`).
String formatExamTitleCase(String raw) {
  final trimmed = raw.replaceAll('\u00A0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (trimmed.isEmpty) return '';
  final words = trimmed.split(' ');
  final out = <String>[];
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final cleanUpper = w.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (_kExamAcronyms.contains(cleanUpper)) {
      out.add(w.toUpperCase());
      continue;
    }
    final lower = w.toLowerCase();
    if (i > 0 && _kLowerConnectors.contains(lower)) {
      out.add(lower);
      continue;
    }
    final parts = w.split('-').map((p) {
      if (p.isEmpty) return p;
      final pu = p.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
      if (_kExamAcronyms.contains(pu)) return p.toUpperCase();
      if (p.length == 1) return p.toUpperCase();
      return '${p[0].toUpperCase()}${p.substring(1).toLowerCase()}';
    }).join('-');
    out.add(parts);
  }
  return out.join(' ');
}

/// Formats raw exam `timeSlot` values cleanly into 12-hour format.
String formatExamTime12Hour(String timeSlot) {
  final raw = timeSlot
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (raw.isEmpty || raw == '-') return 'Time TBA';
  final parts = raw.split(RegExp(r'\s*[-–—]\s*|\s+to\s+', caseSensitive: false));
  final cleanParts = parts.where((p) => p.trim().isNotEmpty).toList();
  if (cleanParts.length >= 2) {
    final s = formatClassTime(cleanParts[0].trim(), use24Hour: false);
    final e = formatClassTime(cleanParts[1].trim(), use24Hour: false);
    return '$s – $e';
  }
  return formatClassTime(raw, use24Hour: false);
}

/// Formats CUIMS `Exam Venue` cleanly as a `Block ...` chip label (never `Room`).
String formatExamBlock(String venue) {
  final clean = venue
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (clean.isEmpty || clean == '-') return '';

  final blockMatch = RegExp(
    r'block\s*(?:no\.?)?\s*[-:]?\s*([A-Za-z0-9-]+)',
    caseSensitive: false,
  ).firstMatch(clean);
  if (blockMatch != null) {
    final id = blockMatch.group(1)!.replaceAll(RegExp(r'[,.)]+$'), '');
    if (id.isNotEmpty) return 'Block ${id.toUpperCase()}';
  }

  // Bare building code like "B4", "C1", "D6"
  if (RegExp(r'^[A-Za-z]{1,2}-?\d{1,2}[A-Za-z]?$').hasMatch(clean)) {
    return 'Block ${clean.toUpperCase()}';
  }

  final low = clean.toLowerCase();
  if (low == 'online-cbt' ||
      low == 'online exam link' ||
      low == 'online' ||
      low == 'cbt') {
    return '';
  }

  // Strip wrapper phrases like "Online Exam Link (...)"
  final stripped = clean
      .replaceAll(RegExp(r'online\s+exam\s+link', caseSensitive: false), '')
      .replaceAll(RegExp(r'[()]'), '')
      .trim();
  return stripped;
}

/// Formats CUIMS `SlotNo` / `New SlotNo` cleanly (`"Slot 30"`, never `"Seat 30"`).
String examSlotLabel(String rawSlot) {
  final clean = rawSlot
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (clean.isEmpty ||
      clean == '-' ||
      clean == '--' ||
      clean.toLowerCase() == 'na' ||
      clean.toLowerCase() == 'n/a') {
    return '';
  }
  if (clean.toLowerCase().startsWith('slot ')) return clean;
  return 'Slot $clean';
}

/// Matches CUIMS wording strictly: `CBT` for Online-CBT, otherwise `Offline`.
String examModeLabel(ExamScheduleEntry e) {
  final blob = '${e.room} ${e.category} ${e.subjectName}'.toLowerCase();
  if (blob.contains('cbt') || blob.contains('online')) return 'CBT';
  return 'Offline';
}

/// Structured match extracted conservatively from CUIMS `Important Message`.
class ExamRoomMatch {
  const ExamRoomMatch({
    required this.rooms,
    this.block = '',
    this.sourceMessage = '',
  });

  /// Extracted room numbers/labels (e.g. `['305']` or `['305', '306']`).
  final List<String> rooms;
  /// Optional block override like `'Block B4'`.
  final String block;
  final String sourceMessage;

  String get roomChipLabel => rooms.isEmpty ? '' : 'Room ${rooms.join(', ')}';
}

String _normalizeCode(String code) =>
    code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

List<String> _splitIntoSegments(List<String> messages) {
  final segments = <String>[];
  for (final msg in messages) {
    final normalized =
        msg.replaceAll('\u00A0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) continue;
    // Split numbered items first, then sentence/semicolon boundaries.
    final numbered = normalized.split(RegExp(r'(?=(?:^|\s)\d+\.\s+)'));
    for (final item in numbered) {
      final cleaned = item.replaceFirst(RegExp(r'^\d+\.\s*'), '').trim();
      if (cleaned.isEmpty) continue;
      final clauses = cleaned.split(RegExp(r'(?<=[.;])\s+'));
      for (final c in clauses) {
        final t = c.trim();
        if (t.length >= 8) segments.add(t);
      }
      // Keep full numbered item as fallback if room sits across two sentences.
      if (clauses.length > 1) {
        segments.add(cleaned);
      }
    }
  }
  return segments;
}

bool _isBoilerplateMessage(String text) {
  final low = text.toLowerCase();
  return _kBoilerplateRejectKeywords.any((kw) => low.contains(kw));
}

bool isExamRelatedMessage(String text) {
  final low = text.toLowerCase();
  if (_isBoilerplateMessage(low)) return false;
  return _kExamContextKeywords.any((kw) => low.contains(kw));
}

List<String> _extractRooms(String segment) {
  final rooms = <String>[];
  final seen = <String>{};
  final pattern = RegExp(
    r'(?:room\s*(?:no\.?|number)?|r\.?\s*no\.?)\s*[-:]?\s*([A-Za-z0-9-]+(?:\s*(?:,|&|and|/)\s*[A-Za-z0-9-]+)*)',
    caseSensitive: false,
  );
  for (final m in pattern.allMatches(segment)) {
    final rawGroup = (m.group(1) ?? '').trim();
    final parts = rawGroup.split(RegExp(r'\s*(?:,|&|and|/)\s*', caseSensitive: false));
    for (final part in parts) {
      final clean = part.replaceAll(RegExp(r'[.,;:)]+$'), '').trim();
      if (clean.isNotEmpty &&
          RegExp(r'\d').hasMatch(clean) &&
          clean.length <= 10 &&
          seen.add(clean.toUpperCase())) {
        rooms.add(clean.toUpperCase());
      }
    }
  }
  return rooms;
}

String _extractBlockFromSegment(String segment) {
  final m = RegExp(
    r'block\s*(?:no\.?)?\s*[-:]?\s*([A-Za-z0-9-]+)',
    caseSensitive: false,
  ).firstMatch(segment);
  if (m == null) return '';
  final id = m.group(1)!.replaceAll(RegExp(r'[.,;:)]+$'), '');
  if (id.isEmpty) return '';
  return 'Block ${id.toUpperCase()}';
}

bool _matchesSubjectName(String segmentLower, String subjectName) {
  final tokens = subjectName
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.length >= 3 && !_kStopwords.contains(t))
      .toSet();
  if (tokens.length < 2) return false;
  var hits = 0;
  for (final t in tokens) {
    if (RegExp('\\b${RegExp.escape(t)}\\b').hasMatch(segmentLower)) {
      hits++;
    }
  }
  return hits >= 2 && (hits / tokens.length) >= 0.8;
}

/// Conservatively matches room allotments from CUIMS `Important Message` items
/// keyed by normalized course code (`_normalizeCode(entry.subjectCode)`).
///
/// Strictly ignores `Pending Documents` / `Document Remarks` / boilerplate
/// notices even when they mention `"Block"` or `"Room No."`.
Map<String, ExamRoomMatch> matchExamRooms(
  List<ExamScheduleEntry> exams,
  List<String> messages,
) {
  if (exams.isEmpty || messages.isEmpty) return const {};
  final segments = _splitIntoSegments(messages);
  final out = <String, ExamRoomMatch>{};

  for (final exam in exams) {
    final normCode = _normalizeCode(exam.subjectCode);
    if (normCode.isEmpty) continue;

    for (final seg in segments) {
      if (_isBoilerplateMessage(seg)) continue;
      final segNormCode = _normalizeCode(seg);
      final segLower = seg.toLowerCase();

      final codeMatch = normCode.length >= 5 && segNormCode.contains(normCode);
      final hasExamCtx = _kExamContextKeywords.any((kw) => segLower.contains(kw));
      final nameMatch = hasExamCtx && _matchesSubjectName(segLower, exam.subjectName);

      if (!codeMatch && !nameMatch) continue;
      final rooms = _extractRooms(seg);
      if (rooms.isEmpty) continue;
      final block = _extractBlockFromSegment(seg);
      out[normCode] = ExamRoomMatch(
        rooms: rooms,
        block: block,
        sourceMessage: seg,
      );
      break;
    }
  }

  return out;
}

String examMatchKey(ExamScheduleEntry e) => _normalizeCode(e.subjectCode);
