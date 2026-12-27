/// Feature capabilities supported by a university adapter.
class PortalCapabilities {
  const PortalCapabilities({
    this.attendance = true,
    this.fullAttendanceReport = true,
    this.timetable = true,
    this.marks = true,
    this.results = true,
    this.dateSheet = true,
    this.courses = true,
    this.feeStatements = true,
    this.leaves = true,
    this.hostel = true,
    this.notices = true,
    this.moocCoordinators = true,
    this.digitalIdCard = true,
    this.mentorDetails = true,
    this.requiresCaptcha = true,
  });

  final bool attendance;
  final bool fullAttendanceReport;
  final bool timetable;
  final bool marks;
  final bool results;
  final bool dateSheet;
  final bool courses;
  final bool feeStatements;
  final bool leaves;
  final bool hostel;
  final bool notices;
  final bool moocCoordinators;
  final bool digitalIdCard;
  final bool mentorDetails;
  final bool requiresCaptcha;
}
