// Code lists the site worker picks from. They are built into the app so they
// work offline.
//
// For now they are copied from the web system's sample data
// (PRIMS-JKR_Terengganu/frontend/src/data). When the server has an endpoint
// for them, load them from there and keep these as the offline fallback.

/// A road maintenance unit (RMU): where the work is done.
class Rmu {
  const Rmu({
    required this.name,
    required this.code,
    required this.division,
    required this.package,
  });

  final String name;

  /// Shown as CODE on the report, and the 2nd part of the reference number.
  final String code;
  final String division;

  /// Package number, e.g. 3 for Package 3 (the P3 of the reference number).
  final int package;

  String get label => '$name ($code)';
}

const rmus = <Rmu>[
  Rmu(name: 'Mukah', code: '304', division: 'Mukah', package: 3),
  Rmu(name: 'Kuching', code: '101', division: 'Kuching', package: 1),
  Rmu(name: 'Sibu', code: '102', division: 'Sibu', package: 1),
];

Rmu? rmuByCode(String? code) {
  for (final rmu in rmus) {
    if (rmu.code == code) return rmu;
  }
  return null;
}

/// A coded item: an activity, or a labour, equipment or material type.
class CodedItem {
  const CodedItem(this.code, this.description, {this.unit = ''});

  final String code;
  final String description;

  /// Default unit, used for materials.
  final String unit;

  String get label => '$code - $description';
}

const activityCodes = <CodedItem>[
  CodedItem('1011', 'Pothole Repair'),
  CodedItem('1012', 'Cold Patch'),
  CodedItem('1021', 'Patch Unpaved Roadway'),
  CodedItem('3013', 'Pavement Resurfacing'),
  CodedItem('3014', 'Regulate Existing Pavement for Resurfacing'),
  CodedItem('3015', 'Crack Sealing'),
  CodedItem('3016', 'Micro Surfacing'),
  CodedItem('3017', 'Chip Sealing'),
  CodedItem('3018', 'Shallow Patching'),
  CodedItem('3019', 'Deep Patching'),
  CodedItem('3023', 'Regravel Unpaved Roadway'),
];

const labourCodes = <CodedItem>[
  CodedItem('L02', 'Crew Supervisor', unit: 'person'),
  CodedItem('L03', 'Driver', unit: 'person'),
  CodedItem('L04', 'Labourer', unit: 'person'),
];

const equipmentCodes = <CodedItem>[
  CodedItem('E12', 'Emulsion Sprayer (Hand)', unit: 'Nr.'),
  CodedItem('E20', 'Pedestrian Roller (0.7 tonnes min.)', unit: 'Nr.'),
  CodedItem('E34', 'Tipper Lorry (10 tonnes)', unit: 'Nr.'),
];

const materialCodes = <CodedItem>[
  CodedItem('M02', 'Asphalt Wearing Course (ACWC14)', unit: 'Cu M'),
  CodedItem('M23', 'Tack Coat (RS-1K or equivalent)', unit: 'L'),
  CodedItem('M25', 'Water', unit: 'L'),
];

/// Units offered for production values and materials.
const units = <String>['m2', 'm3', 'm', 'Cu M', 'L', 'kg', 'tonne', 'Nr.'];

CodedItem? itemByCode(List<CodedItem> list, String? code) {
  for (final item in list) {
    if (item.code == code) return item;
  }
  return null;
}

/// One step of the approval line.
class ApprovalStep {
  const ApprovalStep(this.slot, this.action, this.party, this.designation);

  final int slot;
  final String action;
  final String party;
  final String designation;
}

const contractor = 'Contractor';
const engineeringConsultant = 'S.O. / Engineering Consultant';

/// The six signatures a daily work report collects, in order (from the web
/// system's dwrApprovalLine.js).
const approvalLine = <ApprovalStep>[
  ApprovalStep(1, 'Recorded by', contractor, 'Crew Leader'),
  ApprovalStep(2, 'Verified by', contractor, 'Junior Operation Executive'),
  ApprovalStep(3, 'Verified by', contractor, 'Operation Manager'),
  ApprovalStep(4, 'Verified by', engineeringConsultant, 'Project Engineer'),
  ApprovalStep(5, 'Processed by', engineeringConsultant, 'Design Engineer'),
  ApprovalStep(6, 'Agreed by', engineeringConsultant, 'Penolong Jurutera Awam'),
];
