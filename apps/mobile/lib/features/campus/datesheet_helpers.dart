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
  'migration',
  'scholarship',
  'hostel',
  'library',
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
  'hall',
  'lab',
  'reporting',
  'date sheet',
  'datesheet',
  'admit card',
  'hall ticket',
  'cbt',
];

const _kMonthNames = <String, int>{
  'jan': 1,
  'january': 1,
  'feb': 2,
  'february': 2,
  'mar': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'may': 5,
  'jun': 6,
  'june': 6,
  'jul': 7,
  'july': 7,
  'aug': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'oct': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'dec': 12,
  'december': 12,
};

/// Parses CUIMS exam date strings (`"10 Dec 2026"`, `"08 Dec\n2026"`,
/// `"28 November 2026"`, `dd-MM-yyyy`, `dd/MM/yyyy`, ISO `yyyy-MM-dd`)
/// stripping `\r`, `\n`, `\t`, and `\u00A0`.
DateTime? parseExamDateOnly(String raw) {
  final rawDate = raw
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (rawDate.isEmpty ||
      rawDate.toUpperCase() == 'TBA' ||
      rawDate == '-' ||
      rawDate == '--') {
    return null;
  }

  final iso = DateTime.tryParse(rawDate);
  if (iso != null) return DateTime(iso.year, iso.month, iso.day);

  // Match "10 Dec 2026" / "8 December 2026" / "10-Dec-2026"
  final textMonth = RegExp(
    r'^(\d{1,2})[\s\-/]+([A-Za-z]{3,9})[\s,\-/]+(\d{4})$',
    caseSensitive: false,
  ).firstMatch(rawDate);
  if (textMonth != null) {
    final d = int.tryParse(textMonth.group(1)!);
    final mo = _kMonthNames[textMonth.group(2)!.toLowerCase()];
    final y = int.tryParse(textMonth.group(3)!);
    if (d != null && mo != null && y != null && d >= 1 && d <= 31) {
      return DateTime(y, mo, d);
    }
  }

  final numeric = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$')
      .firstMatch(rawDate);
  if (numeric != null) {
    final d = int.tryParse(numeric.group(1)!);
    final mo = int.tryParse(numeric.group(2)!);
    final y = int.tryParse(numeric.group(3)!);
    if (d != null && mo != null && y != null && mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
      return DateTime(y, mo, d);
    }
  }
  return null;
}

/// Parses an exam's date + start time into a local `DateTime`.
DateTime? parseExamStartDateTime(ExamScheduleEntry e) {
  final base = parseExamDateOnly(e.date);
  if (base == null) return null;

  var startMins = 9 * 60 + 30;
  final slot = e.timeSlot
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final tMatch = RegExp(
    r'(\d{1,2}:\d{2}\s*(?:AM|PM)?)',
    caseSensitive: false,
  ).firstMatch(slot);
  if (tMatch != null) {
    startMins = parseTimeMinutes(tMatch.group(1)!);
  }
  return DateTime(
    base.year,
    base.month,
    base.day,
    startMins ~/ 60,
    startMins % 60,
  );
}

/// Splits formatted `ExamScheduleEntry.category` (`"Final"`, `"MST-1"`,
/// `"Final · Reappear"`, `"Reappear"`) into crisp stage & qualifier badges.
({String stage, String qualifier}) parseExamStageBadge(String rawCategory) {
  final clean = rawCategory
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (clean.isEmpty || clean == '-') return (stage: '', qualifier: '');
  final parts = clean
      .split('·')
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length >= 2) {
    return (stage: parts[0], qualifier: parts[1]);
  }
  return (stage: parts.first, qualifier: '');
}

/// Formats ALL CAPS CUIMS exam names into crisp Title Case while preserving
/// academic acronyms (`II`, `III`, `AI`, `ML`, `OS`, `DBMS`, `OOP`, `CBT`).
String formatExamTitleCase(String raw) {
  final trimmed =
      raw.replaceAll('\u00A0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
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
  final parts =
      raw.split(RegExp(r'\s*[-–—]\s*|\s+to\s+', caseSensitive: false));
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

/// Structured match extracted silently from CUIMS `Important Message` items.
class ExamRoomMatch {
  const ExamRoomMatch({
    required this.rooms,
    this.labelPrefix = 'Room',
    this.block = '',
    this.sourceMessage = '',
    this.confidence = 0,
  });

  /// Extracted room/hall/lab numbers or identifiers (e.g. `['305']`).
  final List<String> rooms;
  /// Display prefix (`'Room'`, `'Hall'`, or `'Lab'`).
  final String labelPrefix;
  /// Optional block override like `'Block B4'`.
  final String block;
  final String sourceMessage;
  final int confidence;

  String get roomChipLabel =>
      rooms.isEmpty ? '' : '$labelPrefix ${rooms.join(', ')}';
}

/// Returns the user-facing room status chip label for Date Sheet, Home hero,
/// and Exam Reminders: confirmed room label when matched, `'Room: TBA'` for
/// upcoming/unannounced exams, or empty string for completed exams without a match.
String examRoomDisplayLabel(
  ExamRoomMatch? match, {
  required bool isCompleted,
}) {
  if (match != null && match.roomChipLabel.isNotEmpty) {
    return match.roomChipLabel;
  }
  return isCompleted ? '' : 'Room: TBA';
}

String _normalizeCode(String code) =>
    code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

List<String> _splitIntoSegments(List<String> messages) {
  final segments = <String>[];
  for (final msg in messages) {
    final normalized =
        msg.replaceAll('\u00A0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) continue;
    final numbered = normalized.split(RegExp(r'(?=(?:^|\s)\d+\.\s+)'));
    for (final item in numbered) {
      final cleaned = item.replaceFirst(RegExp(r'^\d+\.\s*'), '').trim();
      if (cleaned.isEmpty) continue;
      final clauses = cleaned.split(RegExp(r'(?<=[.;])\s+'));
      for (final c in clauses) {
        final t = c.trim();
        if (t.length >= 8) segments.add(t);
      }
      if (clauses.length > 1) {
        segments.add(cleaned);
      }
    }
  }
  return segments;
}

bool _isBoilerplateMessage(String text) {
  final low = text.toLowerCase();
  if (_kBoilerplateRejectKeywords.any((kw) => low.contains(kw))) return true;
  if (RegExp(r'\bfees?\b').hasMatch(low)) return true;
  return false;
}

bool isExamRelatedMessage(String text) {
  final low = text.toLowerCase();
  if (_isBoilerplateMessage(low)) return false;
  return _kExamContextKeywords.any((kw) => low.contains(kw));
}

({String prefix, List<String> rooms})? _extractRooms(String segment) {
  final patterns = <(String, RegExp)>[
    (
      'Room',
      RegExp(
        r'(?:room\s*(?:no\.?|number)?|r\.?\s*no\.?)\s*[-:]?\s*([A-Za-z0-9-]+(?:\s*(?:,|&|and|/)\s*[A-Za-z0-9-]+)*)',
        caseSensitive: false,
      ),
    ),
    (
      'Hall',
      RegExp(
        r'\bhall\s*(?:no\.?)?\s*[-:]?\s*([A-Za-z0-9-]+(?:\s*(?:,|&|and|/)\s*[A-Za-z0-9-]+)*)',
        caseSensitive: false,
      ),
    ),
    (
      'Lab',
      RegExp(
        r'\blab\s*(?:no\.?)?\s*[-:]?\s*([A-Za-z0-9-]+(?:\s*(?:,|&|and|/)\s*[A-Za-z0-9-]+)*)',
        caseSensitive: false,
      ),
    ),
  ];

  for (final (prefix, regex) in patterns) {
    final rooms = <String>[];
    final seen = <String>{};
    for (final m in regex.allMatches(segment)) {
      final rawGroup = (m.group(1) ?? '').trim();
      final parts = rawGroup.split(
        RegExp(r'\s*(?:,|&|and|/)\s*', caseSensitive: false),
      );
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
    if (rooms.isNotEmpty) return (prefix: prefix, rooms: rooms);
  }
  return null;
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

class _ExtractedDate {
  const _ExtractedDate({this.year, required this.month, required this.day});
  final int? year;
  final int month;
  final int day;

  bool matches(DateTime examDate) {
    if (month != examDate.month || day != examDate.day) return false;
    if (year != null && year != examDate.year) return false;
    return true;
  }
}

List<_ExtractedDate> _extractDatesFromSegment(String segment) {
  final out = <_ExtractedDate>[];

  // ISO yyyy-MM-dd
  for (final m in RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b').allMatches(segment)) {
    final y = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final d = int.tryParse(m.group(3)!);
    if (y != null && mo != null && d != null && mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
      out.add(_ExtractedDate(year: y, month: mo, day: d));
    }
  }

  // Numeric dd-MM-yyyy or dd/MM/yyyy
  for (final m in RegExp(r'\b(\d{1,2})[-/](\d{1,2})[-/](\d{4})\b').allMatches(segment)) {
    final d = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final y = int.tryParse(m.group(3)!);
    if (y != null && mo != null && d != null && mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
      out.add(_ExtractedDate(year: y, month: mo, day: d));
    }
  }

  // Named month: "10 Dec 2026", "10-Dec-2026", or "10 Dec"
  for (final m in RegExp(
    r'\b(\d{1,2})[\s\-]+(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)(?:[\s,\-]+(\d{4}))?\b',
    caseSensitive: false,
  ).allMatches(segment)) {
    final d = int.tryParse(m.group(1)!);
    final mo = _kMonthNames[m.group(2)!.toLowerCase()];
    final y = m.group(3) != null ? int.tryParse(m.group(3)!) : null;
    if (d != null && mo != null && d >= 1 && d <= 31) {
      out.add(_ExtractedDate(year: y, month: mo, day: d));
    }
  }

  return out;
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

/// Multi-signal room & block verifier from CUIMS `Important Message` items,
/// keyed by normalized course code (`examMatchKey(entry)`).
///
/// Signals:
/// 1. Hard-rejects boilerplate (`pending documents`, `document remarks`,
///    `migration`, `scholarship`, `hostel`, `fee`, `library`).
/// 2. Subject Code / Course ID match (normalized, hyphens/spaces stripped).
/// 3. Strong Subject Name match (significant-token overlap).
/// 4. Exam Date check: conflicting date rejects the match; matching date boosts
///    confidence.
///
/// Confirmed iff:
/// `(codeMatch && !dateConflict) || (nameMatch && (dateMatch || explicitExamKeyword) && !dateConflict)`
/// AND a room/hall/lab number is extracted.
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
    final examDate = parseExamDateOnly(exam.date);

    ExamRoomMatch? best;
    for (final seg in segments) {
      if (_isBoilerplateMessage(seg)) continue;
      final segNormCode = _normalizeCode(seg);
      final segLower = seg.toLowerCase();

      final codeMatch = normCode.length >= 5 && segNormCode.contains(normCode);
      final hasExamCtx =
          _kExamContextKeywords.any((kw) => segLower.contains(kw));
      final nameMatch = _matchesSubjectName(segLower, exam.subjectName);

      final segDates = _extractDatesFromSegment(seg);
      var dateMatch = false;
      var dateConflict = false;
      if (examDate != null && segDates.isNotEmpty) {
        dateMatch = segDates.any((d) => d.matches(examDate));
        dateConflict = !dateMatch;
      }

      final confirmed = (codeMatch && !dateConflict) ||
          (nameMatch && (dateMatch || hasExamCtx) && !dateConflict);
      if (!confirmed) continue;

      final extracted = _extractRooms(seg);
      if (extracted == null) continue;

      final confidence = (codeMatch ? 10 : 0) +
          (nameMatch ? 6 : 0) +
          (dateMatch ? 4 : 0) +
          (hasExamCtx ? 2 : 0);

      if (best == null || confidence > best.confidence) {
        best = ExamRoomMatch(
          rooms: extracted.rooms,
          labelPrefix: extracted.prefix,
          block: _extractBlockFromSegment(seg),
          sourceMessage: seg,
          confidence: confidence,
        );
      }
    }

    if (best != null) {
      out[normCode] = best;
    }
  }

  return out;
}

String examMatchKey(ExamScheduleEntry e) => _normalizeCode(e.subjectCode);
