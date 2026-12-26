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
    this.returned = false,
    this.revision,
    this.photoIds = const {},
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

  /// Everything that happened to the report on the server, oldest first.
  final List<ApprovalLogEntry> approvalLog;

  final ActivityStatus status;
  final DateTime? submittedAt;

  /// When the server received it. Null until uploaded.
  final DateTime? uploadedAt;

  /// The server's status, e.g. "1/3 pending" or "3/3 completed": how many
  /// steps of [approvalLine] have approved. Null until the server sends one.
  final String? approvalStatus;

  /// An approver rejected it, and it waits for the worker's changes. The
  /// status stays where it was.
  final bool returned;

  /// Goes up by one on the server with every approval, rejection and update.
  /// A higher one there means this copy is old. Null counts as 1.
  final int? revision;

  /// The server's id of each photo it has, by the photo's name on this phone.
  /// A photo not in here is new to the server.
  final Map<String, int> photoIds;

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

  /// Rejected, and waiting for the worker's changes.
  bool get isReturned => isUploaded && returned;

  /// Whether the worker may change its sections. A submitted report only
  /// while it is returned.
  bool get canEdit => isDraft || isReturned;

  /// The last rejection, with its comment. Null when there is none.
  ApprovalLogEntry? get lastRejection => approvalLog
      .where((e) => e.action == ApprovalAction.rejected)
      .lastOrNull;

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
    bool? returned,
    int? revision,
    List<ApprovalLogEntry>? approvalLog,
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
      approvalLog: approvalLog ?? this.approvalLog,
      status: status ?? this.status,
      submittedAt: identical(submittedAt, _keep)
          ? this.submittedAt
          : submittedAt as DateTime?,
      uploadedAt: uploadedAt ?? this.uploadedAt,
      approvalStatus: approvalStatus ?? this.approvalStatus,
      returned: returned ?? this.returned,
      revision: revision ?? this.revision,
      photoIds: photoIds,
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
        'returned': returned,
        'revision': revision,
        'photoIds': photoIds,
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
      approvalLog: ApprovalLogEntry.listFrom(json['approvalLog']),
      status: ActivityStatus.values.asNameMap()[json['status']] ??
          ActivityStatus.draft,
      submittedAt: _time(json['submittedAt']),
      uploadedAt: _time(json['uploadedAt']),
      approvalStatus: json['approvalStatus'] as String?,
      returned: json['returned'] as bool? ?? false,
      revision: (json['revision'] as num?)?.toInt(),
      photoIds: {
        for (final MapEntry(:key, :value)
            in (json['photoIds'] as Map<String, dynamic>? ?? const {}).entries)
          key: (value as num).toInt(),
      },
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

enum ApprovalAction {
  submitted('Submitted'),
  approved('Approved'),
  rejected('Rejected'),
  updated('Corrected and sent back');

  const ApprovalAction(this.label);
  final String label;
}

/// One entry of the approval log. Comes from the server, and is kept in the
/// server's own format.
class ApprovalLogEntry {
  const ApprovalLogEntry({
    required this.action,
    required this.name,
    required this.userLevel,
    required this.at,
    this.step,
    this.comment = '',
    this.changes,
  });

  final ApprovalAction action;

  /// Who did it, and their user level at the time.
  final String name;
  final String userLevel;
  final DateTime at;

  /// The step of [approvalLine] approved or rejected, from 1.
  final int? step;
  final String comment;

  /// What an update changed. Empty when it was sent back as it was; null for
  /// the other actions.
  final List<SectionChange>? changes;

  /// e.g. "Engineering Consultant", or "Admin, for Site Supervisor" when an
  /// Admin acted at another party's step.
  String get role {
    final party =
        approvalLine.where((s) => s.slot == step).firstOrNull?.party;
    return party == null || party == userLevel
        ? userLevel
        : '$userLevel, for $party';
  }

  Map<String, dynamic> toJson() => {
        'action': action.name,
        'step': step,
        'by': {'username': name, 'userLevel': userLevel},
        'comment': comment,
        'changes':
            changes == null ? null : [for (final c in changes!) c.toJson()],
        'at': at.toUtc().toIso8601String(),
      };

  /// The entries in [json], a list from the server or the phone. Anything
  /// that can't be read is left out.
  static List<ApprovalLogEntry> listFrom(Object? json) => [
        for (final e in json is List ? json : const [])
          if (e is Map<String, dynamic>) ?_read(e),
      ];

  static ApprovalLogEntry? _read(Map<String, dynamic> json) {
    final action = ApprovalAction.values.asNameMap()[json['action']];
    final at = _time(json['at']);
    if (action == null || at == null) return null;
    final by = json['by'];
    String text(Object? value) => value is String ? value : '';
    final changes = json['changes'];
    return ApprovalLogEntry(
      action: action,
      name: text(by is Map ? by['username'] : null),
      userLevel: text(by is Map ? by['userLevel'] : null),
      at: at,
      step: json['step'] is int ? json['step'] as int : null,
      comment: text(json['comment']),
      changes: changes is! List
          ? null
          : [
              for (final c in changes)
                if (c is Map<String, dynamic>) SectionChange.fromJson(c),
            ],
    );
  }
}

/// How much of one section an update changed.
class SectionChange {
  const SectionChange(
    this.section, {
    this.added = 0,
    this.changed = 0,
    this.removed = 0,
  });

  /// The server's name for it, e.g. "labour".
  final String section;

  /// Rows, or photos.
  final int added;
  final int changed;
  final int removed;

  static const _names = {
    'accomplishment': 'Accomplishment',
    'labour': 'Labour',
    'equipment': 'Equipment',
    'material': 'Material',
    'photos': 'Photos',
    'remarks': 'General remarks',
    'location': 'Location',
  };

  /// e.g. "Labour: 1 added, 2 changed", or "Location changed".
  String get text {
    final name = _names[section] ?? section;
    if (section == 'remarks' || section == 'location') return '$name changed';
    final parts = [
      if (added > 0) '$added added',
      if (changed > 0) '$changed changed',
      if (removed > 0) '$removed removed',
    ];
    return '$name: ${parts.join(', ')}';
  }

  Map<String, dynamic> toJson() => {
        'section': section,
        'added': added,
        'changed': changed,
        'removed': removed,
      };

  factory SectionChange.fromJson(Map<String, dynamic> json) {
    int count(String key) => json[key] is int ? json[key] as int : 0;
    return SectionChange(
      json['section'] is String ? json['section'] as String : '',
      added: count('added'),
      changed: count('changed'),
      removed: count('removed'),
    );
  }
}

int _idCount = 0;

/// A new id for an activity or a row. Unique on this phone.
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch}-${_idCount++}';
