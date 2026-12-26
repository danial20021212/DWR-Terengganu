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

  /// Default unit: an activity's production value unit, or the unit of a
  /// labour, equipment or material row. Empty when there is none.
  final String unit;

  String get label => '$code - $description';
}

/// A size field on an accomplishment.
enum Dimension { length, width, depth }

/// How an activity's production value is worked out from the size the worker
/// enters (the "Production Value Calculation" column of the activity table).
///
/// The length is entered in km where [lengthInKm], otherwise in metres; width
/// and depth are always in metres. The size is stored in metres either way.
enum Formula {
  /// Typed in by the worker: counts (nos), man-hours (mhrs), 1071's km and
  /// the activities with no unit.
  typed(<Dimension>{}, '', null),
  lengthM({Dimension.length}, 'length (m)', 'm'),
  lengthKm({Dimension.length}, 'length (km)', 'km', lengthInKm: true),

  /// 3015 Crack Sealing: the length, or the width when no length is given.
  lengthOrWidthM(
      {Dimension.length, Dimension.width}, 'length (m) or width (m)', 'm'),
  areaM2({Dimension.length, Dimension.width}, 'length (m) × width (m)', 'm2'),

  /// km × m = 1000 m².
  area1000sqm({Dimension.length, Dimension.width}, 'length (km) × width (m)',
      '1000sqm',
      lengthInKm: true),
  volumeM3({Dimension.length, Dimension.width, Dimension.depth},
      'length (m) × width (m) × depth (m)', 'm3');

  const Formula(this.inputs, this.text, this.unit, {this.lengthInKm = false});

  /// The sizes the value is worked out from.
  final Set<Dimension> inputs;

  /// For the screen, e.g. length (km) × width (m).
  final String text;

  /// The unit the result is in. Null for [typed].
  final String? unit;
  final bool lengthInKm;

  /// Worked out, so the production value can't be typed in (the table's
  /// "Lock Production Field").
  bool get locked => this != Formula.typed;

  /// The production value from the size as entered (the length in km where
  /// [lengthInKm]), to 3 decimals. Null when a size it needs is missing, and
  /// always for [typed].
  double? compute({double? length, double? width, double? depth}) {
    final value = switch (this) {
      Formula.typed => null,
      Formula.lengthM || Formula.lengthKm => length,
      Formula.lengthOrWidthM => length ?? width,
      Formula.areaM2 || Formula.area1000sqm =>
        length == null || width == null ? null : length * width,
      Formula.volumeM3 => length == null || width == null || depth == null
          ? null
          : length * width * depth,
    };
    return value == null ? null : double.parse(value.toStringAsFixed(3));
  }
}

/// An activity: its production value unit and how the value is worked out.
class ActivityItem extends CodedItem {
  const ActivityItem(super.code, super.description,
      {super.unit = '',
      this.formula = Formula.typed,
      this.extras = const <Dimension>{}});

  final Formula formula;

  /// Sizes that may be filled in but don't change the production value (the
  /// table's "Extra Value can be filled").
  final Set<Dimension> extras;

  /// The size fields shown for this activity, in form order.
  List<Dimension> get dimensions => [
        for (final d in Dimension.values)
          if (formula.inputs.contains(d) || extras.contains(d)) d,
      ];
}

const _depth = {Dimension.depth};

/// The 38 activities, from the "Production Value Locking by Accomplishment"
/// table: each one's production value unit, how the value is worked out and
/// which extra size may be filled in. Choosing one sets the unit on the
/// accomplishment. 9195 and 9500 have no unit.
const activityCodes = <ActivityItem>[
  ActivityItem('1011', 'Pothole Repair',
      unit: 'm2', formula: Formula.areaM2, extras: _depth),
  ActivityItem('1012', 'Cold Patch',
      unit: 'm2', formula: Formula.areaM2, extras: _depth),
  ActivityItem('1021', 'Patch Unpaved Roadway',
      unit: 'm3', formula: Formula.volumeM3),
  ActivityItem('1031', 'Patch Unpaved Shoulder',
      unit: 'm3', formula: Formula.volumeM3),
  ActivityItem('1032', 'Shoulder Grass Cutting',
      unit: '1000sqm', formula: Formula.area1000sqm),
  ActivityItem('1041', 'Clear Drain Waterway',
      unit: 'km', formula: Formula.lengthKm),
  ActivityItem('1042', 'Drain Grass Cutting',
      unit: '1000sqm', formula: Formula.area1000sqm),
  ActivityItem('1043', 'Clean Drains on Slope',
      unit: 'km', formula: Formula.lengthKm),
  ActivityItem('1051', 'Routine Culvert Maintenance', unit: 'nos'),
  ActivityItem('1061', 'Routine Bridge Maintenance', unit: 'nos'),
  ActivityItem('1071', 'Maintain Road Furniture', unit: 'km'),
  ActivityItem('1072', 'Pavement Painting',
      unit: 'm2', formula: Formula.areaM2),
  ActivityItem('1073', 'Road Kerb Painting',
      unit: 'm', formula: Formula.lengthM),
  ActivityItem('3013', 'Pavement Resurfacing',
      unit: '1000sqm', formula: Formula.area1000sqm, extras: _depth),
  ActivityItem('3014', 'Regulate Existing Pavement for Resurfacing',
      unit: 'm3', formula: Formula.volumeM3),
  ActivityItem('3015', 'Crack Sealing',
      unit: 'm', formula: Formula.lengthOrWidthM, extras: _depth),
  ActivityItem('3016', 'Micro Sealing',
      unit: '1000sqm', formula: Formula.area1000sqm, extras: _depth),
  ActivityItem('3017', 'Chip Sealing',
      unit: '1000sqm', formula: Formula.area1000sqm, extras: _depth),
  ActivityItem('3018', 'Shallow Patching',
      unit: 'm2', formula: Formula.areaM2, extras: _depth),
  ActivityItem('3019', 'Deep Patching',
      unit: 'm2', formula: Formula.areaM2, extras: _depth),
  ActivityItem('3022', 'Reshape Unpaved Roadway',
      unit: 'km', formula: Formula.lengthKm, extras: {Dimension.width}),
  ActivityItem('3023', 'Regravel Unpaved Roadway',
      unit: '1000sqm', formula: Formula.area1000sqm),
  ActivityItem('3024', 'Grade and Roll Unpaved Road',
      unit: 'km', formula: Formula.lengthKm, extras: {Dimension.width}),
  ActivityItem('4033', 'Reshape Unpaved Shoulder',
      unit: '1000sqm', formula: Formula.area1000sqm),
  ActivityItem('4034', 'Replenish Unpaved Shoulder',
      unit: '1000sqm', formula: Formula.area1000sqm),
  ActivityItem('4044', 'Reinstate Side Ditch (Grader)',
      unit: 'km', formula: Formula.lengthKm),
  ActivityItem('4045', 'Clean, Clear, Reshape Earth Drain by Excavator',
      unit: 'km', formula: Formula.lengthKm),
  ActivityItem('6052', 'Clear Culvert Waterway', unit: 'nos'),
  ActivityItem('6062', 'Repair Timber Bridge Deck', unit: 'nos'),
  ActivityItem('6063', 'Clear Bridge Waterway', unit: 'nos'),
  ActivityItem('7074', 'Ordinary Thermoplastic Marking',
      unit: 'm2', formula: Formula.areaM2),
  ActivityItem('7075', 'All Weather Thermoplastic Marking',
      unit: 'm2', formula: Formula.areaM2),
  ActivityItem('9091', 'Other Road Maintenance', unit: 'mhrs'),
  ActivityItem('9092', 'Clear Road Reserve',
      unit: 'km', formula: Formula.lengthKm),
  ActivityItem('9093', 'Non-Road Maintenance Activities', unit: 'mhrs'),
  ActivityItem('9194', 'Emergency Maintenance', unit: 'mhrs'),
  ActivityItem('9195', 'Structure Distress Investigation'),
  ActivityItem('9500', 'Provision of Project Vehicles'),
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

T? itemByCode<T extends CodedItem>(List<T> list, String? code) {
  for (final item in list) {
    if (item.code == code) return item;
  }
  return null;
}

/// One step of the approval line.
class ApprovalStep {
  const ApprovalStep(this.slot, this.party);

  final int slot;
  final String party;
}

/// Who approves a submitted report, in order. The server's status counts the
/// approvals so far: 0/3 pending (waiting for the Site Supervisor), 1/3
/// pending, 2/3 pending, then 3/3 completed once JKR approves. A rejection
/// leaves the status where it is: the worker corrects the report, and it
/// waits for the same step again.
const approvalLine = <ApprovalStep>[
  ApprovalStep(1, 'Site Supervisor'),
  ApprovalStep(2, 'Engineering Consultant'),
  ApprovalStep(3, 'JKR'),
];
