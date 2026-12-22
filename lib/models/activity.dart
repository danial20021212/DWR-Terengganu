import '../data/reference_data.dart';
import '../utils/format.dart';
import 'site_location.dart';

/// Most photos one activity can have, before and after together.
const maxPhotosPerActivity = 20;

// Says "leave as it is" for nullable values in copyWith.
const _keep = Object();

/// One daily work report activity: the main details plus the rows of each
/// section. A draft can be opened and continued any number of times.
class Activity {
  const Activity({
    required this.id,
    required this.userId,
    required this.createdAt,
    required this.updatedAt,
    required this.date,
    required this.rmuCode,
    required this.rmuName,
    required this.division,
    required this.package,
    required this.crewName,
    this.sn,
    this.accomplishments = const [],
    this.labour = const [],
    this.equipment = const [],
    this.material = const [],
    this.generalRemarks = '',
    this.beforePhotos = const [],
    this.afterPhotos = const [],
    this.location,
    this.approvalLog = const [],
    this.status = ActivityStatus.draft,
    this.submittedAt,
    this.uploadedAt,
    this.approvalStatus,
    this.uploadError,
    this.lastSection = ActivitySection.accomplishment,
  });

  final String id;
  final int userId;
  final DateTime createdAt;
  final DateTime updatedAt;

  // ----- Main details -----

  /// The day the work was done (a date with no time). Shown as REPORTED AT.
  final DateTime date;

  // The RMU's details are copied in, so the report keeps them even if the
  // code list changes later.
  final String rmuCode;
  final String rmuName;
  final String division;
  final int package;

  final String crewName;

  /// Serial number. The server gives it when it receives the activity, so
  /// it is null until then.
  final int? sn;

  // ----- Sections -----
  final List<AccomplishmentRow> accomplishments;
  final List<ResourceRow> labour;
  final List<ResourceRow> equipment;
  final List<ResourceRow> material;
  final String generalRemarks;

  /// Photo file names (see PhotoStore), oldest first.
  final List<String> beforePhotos;
  final List<String> afterPhotos;

  /// Where the work was done. The first photo records it, or the worker
  /// captures or pins it in the Image tab.
  final SiteLocation? location;

  /// Filled by the server as approvers sign. Empty on the phone for now.
  final List<ApprovalLogEntry> approvalLog;

  final ActivityStatus status;
  final DateTime? submittedAt;

  /// When the server received it. Null until uploaded.
  final DateTime? uploadedAt;

  /// The server's status, e.g. "1/3 pending" or "3/3 completed": how many
  /// steps of [approvalLine] have approved. Null until the server sends one.
  final String? approvalStatus;

  /// Why the server sent it back to the drafts, shown until it is
  /// submitted again.
  final String? uploadError;

  /// The tab that was open last, so a draft reopens where it was left.
  final ActivitySection lastSection;

  bool get isDraft => status == ActivityStatus.draft;
  bool get isSubmitted => status == ActivityStatus.submitted;

  /// Submitted on the phone, and the server has it.
  bool get isUploaded => isSubmitted && sn != null;

  /// Submitted on the phone, but not sent to the server yet.
  bool get waitingToUpload => isSubmitted && sn == null;

  /// How many steps of [approvalLine] have approved, read from
  /// [approvalStatus]. 0 while the server has not sent a status.
  int get approvalsDone {
    final done = int.tryParse(approvalStatus?.split('/').first.trim() ?? '');
    return (done ?? 0).clamp(0, approvalLine.length);
  }

  /// On the server and approved by every step of [approvalLine].
  bool get isApprovalCompleted =>
      isUploaded && approvalsDone == approvalLine.length;

  /// The step whose approval the report waits for. Null before it is on the
  /// server, and once it is completed.
  ApprovalStep? get pendingWith => isUploaded && !isApprovalCompleted
      ? approvalLine[approvalsDone]
      : null;

  /// The status as the server stores it, e.g. "1/3 pending".
  String get approvalStatusLabel {
    final steps = approvalLine.length;
    return isApprovalCompleted
        ? '$steps/$steps completed'
        : '$approvalsDone/$steps pending';
  }

  int get weekNo => isoWeek(date);

  /// The activities done, from the accomplishment rows, each once, e.g.
  /// "3018 - Shallow Patching". Empty when there are no rows yet.
  String get activitySummary {
    final labels = <String>{
      for (final row in accomplishments)
        if (row.activityCode.isNotEmpty) row.activityLabel,
    };
    return labels.join(', ');
  }

  /// The first row's activity code, shown on photos as on the web system.
  String get mainActivityCode =>
      accomplishments.isEmpty ? '' : accomplishments.first.activityCode;

  /// e.g. P3/304/Mukah/2026/Dec/test/144275. The SN is a dash until the
  /// server gives one.
  String get referenceNumber => [
        'P$package',
        rmuCode,
        rmuName,
        date.year,
        monthName(date.month),
        crewName.trim(),
        sn ?? '-',
      ].join('/');

  /// The rows in one section, for counts on the tabs. Null for sections that
  /// have no rows.
  int? rowCount(ActivitySection section) => switch (section) {
        ActivitySection.approvalLog => approvalLog.length,
        ActivitySection.accomplishment => accomplishments.length,
        ActivitySection.labour => labour.length,
        ActivitySection.equipment => equipment.length,
        ActivitySection.material => material.length,
        ActivitySection.images => beforePhotos.length + afterPhotos.length,
        ActivitySection.remarks || ActivitySection.approval => null,
      };

  /// Whether the worker has put something in this section.
  bool isFilled(ActivitySection section) => switch (section) {
        ActivitySection.remarks => generalRemarks.trim().isNotEmpty,
        ActivitySection.approval => isSubmitted,
        _ => (rowCount(section) ?? 0) > 0,
      };

  /// What still has to be done before this can be submitted. Empty = ready.
  List<String> get missingForSubmit => [
        if (rmuCode.isEmpty) 'Choose the RMU (Edit Details).',
        if (crewName.trim().isEmpty) 'Enter the crew name (Edit Details).',
        if (accomplishments.isEmpty) 'Add at least one accomplishment.',
        if (accomplishments.any((r) => r.activityCode.isEmpty))
          'Choose the activity of every accomplishment.',
        if (labour.isEmpty) 'Add at least one labour row.',
        if (location == null) 'Add the location (Image tab).',
      ];

  List<String> photos(PhotoKind kind) => switch (kind) {
        PhotoKind.before => beforePhotos,
        PhotoKind.after => afterPhotos,
      };

  Activity withPhotos(PhotoKind kind, List<String> names) => switch (kind) {
        PhotoKind.before => copyWith(beforePhotos: names),
        PhotoKind.after => copyWith(afterPhotos: names),
      };

  List<String> get allPhotos => [...beforePhotos, ...afterPhotos];

  Activity copyWith({
    DateTime? updatedAt,
    DateTime? date,
    Rmu? rmu,
    String? crewName,
    List<AccomplishmentRow>? accomplishments,
    List<ResourceRow>? labour,
    List<ResourceRow>? equipment,
    List<ResourceRow>? material,
    String? generalRemarks,
    List<String>? beforePhotos,
    List<String>? afterPhotos,
    Object? location = _keep,
    ActivityStatus? status,
    Object? submittedAt = _keep,
    int? sn,
    DateTime? uploadedAt,
    String? approvalStatus,
    Object? uploadError = _keep,
    ActivitySection? lastSection,
  }) {
    return Activity(
      id: id,
      userId: userId,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      date: date ?? this.date,
      rmuCode: rmu?.code ?? rmuCode,
      rmuName: rmu?.name ?? rmuName,
      division: rmu?.division ?? division,
      package: rmu?.package ?? package,
      crewName: crewName ?? this.crewName,
      sn: sn ?? this.sn,
      accomplishments: accomplishments ?? this.accomplishments,
      labour: labour ?? this.labour,
      equipment: equipment ?? this.equipment,
      material: material ?? this.material,
      generalRemarks: generalRemarks ?? this.generalRemarks,
      beforePhotos: beforePhotos ?? this.beforePhotos,
      afterPhotos: afterPhotos ?? this.afterPhotos,
      location: identical(location, _keep)
          ? this.location
          : location as SiteLocation?,
      approvalLog: approvalLog,
      status: status ?? this.status,
      submittedAt: identical(submittedAt, _keep)
          ? this.submittedAt
          : submittedAt as DateTime?,
      uploadedAt: uploadedAt ?? this.uploadedAt,
      approvalStatus: approvalStatus ?? this.approvalStatus,
      uploadError: identical(uploadError, _keep)
          ? this.uploadError
          : uploadError as String?,
      lastSection: lastSection ?? this.lastSection,
    );
  }

  /// Takes the main details (date, RMU, crew) from [other] and
  /// keeps everything else.
  Activity withDetailsOf(Activity other) => copyWith(
        date: other.date,
        rmu: Rmu(
          name: other.rmuName,
          code: other.rmuCode,
          division: other.division,
          package: other.package,
        ),
        crewName: other.crewName,
      );

  /// The rows of one of the labour, equipment or material sections.
  List<ResourceRow> resources(ResourceKind kind) => switch (kind) {
        ResourceKind.labour => labour,
        ResourceKind.equipment => equipment,
        ResourceKind.material => material,
      };

  Activity withResources(ResourceKind kind, List<ResourceRow> rows) =>
      switch (kind) {
        ResourceKind.labour => copyWith(labour: rows),
        ResourceKind.equipment => copyWith(equipment: rows),
        ResourceKind.material => copyWith(material: rows),
      };

  // Times are stored in UTC; the date is stored as a plain day (2026-12-18).
  Map<String, dynamic> toJson() => {
        'version': 1,
        'id': id,
        'userId': userId,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'date': isoDay(date),
        'rmuCode': rmuCode,
        'rmuName': rmuName,
        'division': division,
        'package': package,
        'crewName': crewName,
        'sn': sn,
        'accomplishments': [for (final r in accomplishments) r.toJson()],
        'labour': [for (final r in labour) r.toJson()],
        'equipment': [for (final r in equipment) r.toJson()],
        'material': [for (final r in material) r.toJson()],
        'generalRemarks': generalRemarks,
        'beforePhotos': beforePhotos,
        'afterPhotos': afterPhotos,
        'location': location?.toJson(),
        'approvalLog': [for (final e in approvalLog) e.toJson()],
        'status': status.name,
        'submittedAt': submittedAt?.toUtc().toIso8601String(),
        'uploadedAt': uploadedAt?.toUtc().toIso8601String(),
        'approvalStatus': approvalStatus,
        'uploadError': uploadError,
        'lastSection': lastSection.name,
      };

  factory Activity.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) read) => [
          for (final e in (json[key] as List? ?? const []))
            read(e as Map<String, dynamic>),
        ];
    List<String> names(String key) =>
        [for (final e in (json[key] as List? ?? const [])) e as String];
    final created = DateTime.parse(json['createdAt'] as String);
    return Activity(
      id: json['id'] as String,
      userId: (json['userId'] as num).toInt(),
      createdAt: created,
      updatedAt: _time(json['updatedAt']) ?? created,
      date: parseIsoDay(json['date'] as String?) ?? malaysiaToday(created),
      rmuCode: json['rmuCode'] as String? ?? '',
      rmuName: json['rmuName'] as String? ?? '',
      division: json['division'] as String? ?? '',
      package: (json['package'] as num?)?.toInt() ?? 0,
      crewName: json['crewName'] as String? ?? '',
      sn: (json['sn'] as num?)?.toInt(),
      accomplishments: [
        for (final row in list('accomplishments', AccomplishmentRow.fromJson))
          row.activityCode.isEmpty ? row.withActivityOf(json) : row,
      ],
      labour: list('labour', ResourceRow.fromJson),
      equipment: list('equipment', ResourceRow.fromJson),
      material: list('material', ResourceRow.fromJson),
      generalRemarks: json['generalRemarks'] as String? ?? '',
      beforePhotos: names('beforePhotos'),
      afterPhotos: names('afterPhotos'),
      location: json['location'] == null
          ? null
          : SiteLocation.fromJson(json['location'] as Map<String, dynamic>),
      approvalLog: list('approvalLog', ApprovalLogEntry.fromJson),
      status: ActivityStatus.values.asNameMap()[json['status']] ??
          ActivityStatus.draft,
      submittedAt: _time(json['submittedAt']),
      uploadedAt: _time(json['uploadedAt']),
      approvalStatus: json['approvalStatus'] as String?,
      uploadError: json['uploadError'] as String?,
      lastSection: ActivitySection.values.asNameMap()[json['lastSection']] ??
          ActivitySection.accomplishment,
    );
  }
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

double? _number(Object? value) => (value as num?)?.toDouble();

enum ActivityStatus { draft, submitted }

/// The tabs of an activity, in the order the web system shows them.
enum ActivitySection {
  approvalLog('Approval Log'),
  accomplishment('Accomplishment'),
  labour('Labour'),
  equipment('Equipment'),
  material('Material'),
  remarks('General Remarks'),
  images('Image'),
  approval('Approval');

  const ActivitySection(this.label);
  final String label;
}

/// Before and after photos of the work.
enum PhotoKind {
  before('Before'),
  after('After');

  const PhotoKind(this.label);
  final String label;
}

/// Labour, equipment and material rows are the same shape.
enum ResourceKind {
  labour('Labour', ActivitySection.labour, labourCodes),
  equipment('Equipment', ActivitySection.equipment, equipmentCodes),
  material('Material', ActivitySection.material, materialCodes);

  const ResourceKind(this.label, this.section, this.codes);
  final String label;
  final ActivitySection section;
  final List<CodedItem> codes;

  /// Only material rows let the worker choose a unit.
  bool get hasUnit => this == material;
}

/// One line of work done: where, when and how much.
class AccomplishmentRow {
  const AccomplishmentRow({
    required this.id,
    required this.activityCode,
    required this.activityDescription,
    required this.routeNo,
    this.chainageFrom = '',
    this.chainageTo = '',
    this.siteRef = '',
    this.arrive = '',
    this.depart = '',
    this.length,
    this.width,
    this.depth,
    this.productionValue,
    this.unit = 'm2',
    this.remarks = '',
  });

  final String id;

  /// The activity done, e.g. 3018 Shallow Patching.
  final String activityCode;
  final String activityDescription;

  final String routeNo;

  /// e.g. 0+200. Kept as typed.
  final String chainageFrom;
  final String chainageTo;

  /// L, R or L/R: the side of the road.
  final String siteRef;

  /// Time of day, e.g. 08:00. Empty when not entered.
  final String arrive;
  final String depart;

  /// In metres.
  final double? length;
  final double? width;
  final double? depth;

  /// The production value, in [unit].
  final double? productionValue;
  final String unit;
  final String remarks;

  String get chainage => chainageFrom.isEmpty && chainageTo.isEmpty
      ? ''
      : '$chainageFrom ~ $chainageTo';

  String get activityLabel => activityDescription.isEmpty
      ? activityCode
      : '$activityCode - $activityDescription';

  /// Drafts saved before each row had its own activity kept one activity for
  /// the whole report. This gives such a row that activity.
  AccomplishmentRow withActivityOf(Map<String, dynamic> oldActivity) {
    final code = oldActivity['activityCode'];
    if (code is! String || code.isEmpty) return this;
    final row = toJson()
      ..['activityCode'] = code
      ..['activityDescription'] =
          oldActivity['activityDescription'] as String? ?? '';
    return AccomplishmentRow.fromJson(row);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'activityCode': activityCode,
        'activityDescription': activityDescription,
        'routeNo': routeNo,
        'chainageFrom': chainageFrom,
        'chainageTo': chainageTo,
        'siteRef': siteRef,
        'arrive': arrive,
        'depart': depart,
        'length': length,
        'width': width,
        'depth': depth,
        'productionValue': productionValue,
        'unit': unit,
        'remarks': remarks,
      };

  factory AccomplishmentRow.fromJson(Map<String, dynamic> json) =>
      AccomplishmentRow(
        id: json['id'] as String,
        activityCode: json['activityCode'] as String? ?? '',
        activityDescription: json['activityDescription'] as String? ?? '',
        routeNo: json['routeNo'] as String? ?? '',
        chainageFrom: json['chainageFrom'] as String? ?? '',
        chainageTo: json['chainageTo'] as String? ?? '',
        siteRef: json['siteRef'] as String? ?? '',
        arrive: json['arrive'] as String? ?? '',
        depart: json['depart'] as String? ?? '',
        length: _number(json['length']),
        width: _number(json['width']),
        depth: _number(json['depth']),
        // Drafts saved before the rename call it quantity.
        productionValue:
            _number(json['productionValue'] ?? json['quantity']),
        unit: json['unit'] as String? ?? '',
        remarks: json['remarks'] as String? ?? '',
      );
}

/// One labour, equipment or material line.
class ResourceRow {
  const ResourceRow({
    required this.id,
    required this.code,
    required this.description,
    required this.quantity,
    this.unit = '',
    this.remarks = '',
  });

  final String id;
  final String code;
  final String description;
  final double quantity;
  final String unit;
  final String remarks;

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'description': description,
        'quantity': quantity,
        'unit': unit,
        'remarks': remarks,
      };

  factory ResourceRow.fromJson(Map<String, dynamic> json) => ResourceRow(
        id: json['id'] as String,
        code: json['code'] as String? ?? '',
        description: json['description'] as String? ?? '',
        quantity: _number(json['quantity']) ?? 0,
        unit: json['unit'] as String? ?? '',
        remarks: json['remarks'] as String? ?? '',
      );
}

/// One approver's decision. Comes from the server.
class ApprovalLogEntry {
  const ApprovalLogEntry({
    required this.name,
    required this.designation,
    required this.at,
    required this.approved,
    this.remarks = '',
  });

  final String name;
  final String designation;
  final DateTime at;
  final bool approved;
  final String remarks;

  Map<String, dynamic> toJson() => {
        'name': name,
        'designation': designation,
        'at': at.toUtc().toIso8601String(),
        'approved': approved,
        'remarks': remarks,
      };

  factory ApprovalLogEntry.fromJson(Map<String, dynamic> json) =>
      ApprovalLogEntry(
        name: json['name'] as String? ?? '',
        designation: json['designation'] as String? ?? '',
        at: _time(json['at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
        approved: json['approved'] as bool? ?? true,
        remarks: json['remarks'] as String? ?? '',
      );
}

int _idCount = 0;

/// A new id for an activity or a row. Unique on this phone.
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch}-${_idCount++}';
