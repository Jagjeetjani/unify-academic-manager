import 'package:portal_engine/portal_engine.dart';
import '../campus/profile_id_card_page.dart';

/// Pure-Dart models & helpers for Unify's verified Campus Contacts directory.
class CampusContactCategory {
  const CampusContactCategory._();

  static const String emergency = 'emergency';
  static const String hostelTransport = 'hostel_transport';
  static const String examsPortals = 'exams_portals';
  static const String academicsAdmin = 'academics_admin';
  static const String supportCampus = 'support_campus';

  static const List<String> orderedKeys = [
    emergency,
    hostelTransport,
    examsPortals,
    academicsAdmin,
    supportCampus,
  ];

  static String label(String key) => switch (key) {
        emergency => 'Emergency & SOS',
        hostelTransport => 'Hostel & Transport',
        examsPortals => 'Exams & Portals',
        academicsAdmin => 'Academics & Admin',
        supportCampus => 'Support & Campus',
        _ => 'Other',
      };

  static String chipLabel(String key) => switch (key) {
        emergency => 'SOS',
        hostelTransport => 'Hostel & Bus',
        examsPortals => 'Exams',
        academicsAdmin => 'Admin & Fees',
        supportCampus => 'Support',
        _ => key,
      };
}

class IvrOption {
  const IvrOption({required this.digit, required this.label});
  final String digit;
  final String label;

  factory IvrOption.fromJson(Map<String, dynamic> j) => IvrOption(
        digit: j['digit']?.toString().trim() ?? '',
        label: j['label']?.toString().trim() ?? '',
      );

  Map<String, dynamic> toJson() => {'digit': digit, 'label': label};
}

class StudentInfoDesk {
  const StudentInfoDesk({required this.desk, required this.coverage});
  final String desk;
  final String coverage;

  factory StudentInfoDesk.fromJson(Map<String, dynamic> j) => StudentInfoDesk(
        desk: j['desk']?.toString().trim() ?? '',
        coverage: j['coverage']?.toString().trim() ?? '',
      );

  Map<String, dynamic> toJson() => {'desk': desk, 'coverage': coverage};
}

class CampusContact {
  const CampusContact({
    required this.id,
    required this.title,
    required this.category,
    this.shortLabel = '',
    this.phones = const [],
    this.emails = const [],
    this.location = '',
    this.hours = '',
    this.notes = '',
    this.tags = const [],
  });

  final String id;
  final String title;
  final String shortLabel;
  final String category;
  final List<String> phones;
  final List<String> emails;
  final String location;
  final String hours;
  final String notes;
  final List<String> tags;

  String get sosLabel => shortLabel.isNotEmpty ? shortLabel : title;
  bool get isEmergency => category == CampusContactCategory.emergency;

  bool matchesQuery(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final haystack = [
      title,
      shortLabel,
      category,
      CampusContactCategory.label(category),
      location,
      hours,
      notes,
      ...tags,
      ...phones,
      ...emails,
    ].join(' ').toLowerCase();
    return tokens.every(haystack.contains);
  }

  factory CampusContact.fromJson(Map<String, dynamic> j) => CampusContact(
        id: j['id']?.toString().trim() ?? '',
        title: j['title']?.toString().trim() ?? '',
        shortLabel: j['shortLabel']?.toString().trim() ?? '',
        category: j['category']?.toString().trim() ?? '',
        phones: (j['phones'] as List<dynamic>? ?? const [])
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toList(),
        emails: (j['emails'] as List<dynamic>? ?? const [])
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toList(),
        location: j['location']?.toString().trim() ?? '',
        hours: j['hours']?.toString().trim() ?? '',
        notes: j['notes']?.toString().trim() ?? '',
        tags: (j['tags'] as List<dynamic>? ?? const [])
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (shortLabel.isNotEmpty) 'shortLabel': shortLabel,
        'category': category,
        'phones': phones,
        'emails': emails,
        if (location.isNotEmpty) 'location': location,
        if (hours.isNotEmpty) 'hours': hours,
        if (notes.isNotEmpty) 'notes': notes,
        'tags': tags,
      };
}

class CampusContactsDirectory {
  const CampusContactsDirectory({
    required this.schemaVersion,
    required this.lastVerified,
    required this.helplineIvr,
    required this.infoDesks,
    required this.contacts,
  });

  final int schemaVersion;
  final String lastVerified;
  final List<IvrOption> helplineIvr;
  final List<StudentInfoDesk> infoDesks;
  final List<CampusContact> contacts;

  bool get isValid => schemaVersion >= 1 && contacts.isNotEmpty;

  List<CampusContact> get emergencyContacts =>
      contacts.where((c) => c.isEmergency).toList();

  factory CampusContactsDirectory.fromJson(Map<String, dynamic> j) =>
      CampusContactsDirectory(
        schemaVersion: (j['schemaVersion'] as num?)?.toInt() ?? 0,
        lastVerified: j['lastVerified']?.toString().trim() ?? '',
        helplineIvr: (j['helplineIvr'] as List<dynamic>? ?? const [])
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => IvrOption.fromJson(
                  m.map((k, v) => MapEntry(k.toString(), v)),
                ))
            .where((o) => o.digit.isNotEmpty && o.label.isNotEmpty)
            .toList(),
        infoDesks: (j['infoDesks'] as List<dynamic>? ?? const [])
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => StudentInfoDesk.fromJson(
                  m.map((k, v) => MapEntry(k.toString(), v)),
                ))
            .where((d) => d.desk.isNotEmpty)
            .toList(),
        contacts: (j['contacts'] as List<dynamic>? ?? const [])
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => CampusContact.fromJson(
                  m.map((k, v) => MapEntry(k.toString(), v)),
                ))
            .where((c) => c.title.isNotEmpty && c.category.isNotEmpty)
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'lastVerified': lastVerified,
        'helplineIvr': helplineIvr.map((e) => e.toJson()).toList(),
        'infoDesks': infoDesks.map((e) => e.toJson()).toList(),
        'contacts': contacts.map((e) => e.toJson()).toList(),
      };
}

/// Filters [contacts] by optional category (`''` / `'all'` shows all) and keyword query.
List<CampusContact> filterCampusContacts({
  required List<CampusContact> contacts,
  String query = '',
  String category = '',
}) {
  final cat = category.trim();
  return contacts.where((c) {
    if (cat.isNotEmpty && cat != 'all' && c.category != cat) return false;
    return c.matchesQuery(query);
  }).toList();
}

/// Formats `"2026-12"` cleanly as `"Verified Dec 2026"`.
String formatContactsVerifiedLabel(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(clean);
  if (m != null) {
    final year = m.group(1)!;
    final monthNum = int.tryParse(m.group(2)!) ?? 0;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    if (monthNum >= 1 && monthNum <= 12) {
      return 'Verified ${months[monthNum - 1]} $year';
    }
  }
  return 'Verified $clean';
}

/// Human-friendly display formatter for institutional phone numbers.
String formatCampusPhone(String raw) {
  final clean = raw.trim();
  if (clean == '18002571800') return '1800-257-1800';
  if (clean == '1800121288800') return '1800-1212-88800';
  if (clean.startsWith('+91') && clean.length == 13) {
    return '+91 ${clean.substring(3, 8)} ${clean.substring(8)}';
  }
  if (clean.startsWith('0160') && clean.length == 11) {
    return '${clean.substring(0, 4)}-${clean.substring(4)}';
  }
  return clean;
}

/// Builds an on-device `mailto:` URI pre-filled with locally cached student metadata
/// (never transmitted or logged). Falls back to a clean blank template when unavailable.
Uri buildInstitutionalMailtoUri({
  required String email,
  StudentProfile? profile,
}) {
  final uid = profile?.uid.trim() ?? '';
  final name = profile?.name.trim() ?? '';
  final program = cleanProgramLabel(profile?.program ?? '');
  final section = profile?.section.trim() ?? '';

  if (uid.isEmpty && name.isEmpty && program.isEmpty && section.isEmpty) {
    return Uri(scheme: 'mailto', path: email.trim());
  }

  final subject = uid.isNotEmpty ? 'Query — $uid' : 'Student Query';
  final sigLines = <String>[
    '',
    '',
    'Regards,',
    if (name.isNotEmpty) name,
    if (uid.isNotEmpty) 'UID: $uid',
    if (program.isNotEmpty) 'Program: $program',
    if (section.isNotEmpty) 'Section: $section',
  ];

  // Encode spaces cleanly as `%20` for universal iOS Mail & Android Gmail compatibility.
  final query =
      'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(sigLines.join('\n'))}';
  return Uri(scheme: 'mailto', path: email.trim(), query: query);
}

/// Returns `true` when [fetchedAtIso] is younger than [ttl].
bool isContactsCacheFresh(
  String fetchedAtIso, {
  DateTime? now,
  Duration ttl = const Duration(hours: 6),
}) {
  final raw = fetchedAtIso.trim();
  if (raw.isEmpty) return false;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return false;
  final refNow = now ?? DateTime.now();
  final age = refNow.difference(parsed);
  return !age.isNegative && age < ttl;
}
