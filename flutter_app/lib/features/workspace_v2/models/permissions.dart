class FeatureAccess {
  final bool view;
  final bool create;
  final bool edit;
  final bool delete;
  final int? historyDays;

  const FeatureAccess({
    this.view = true,
    this.create = true,
    this.edit = true,
    this.delete = false,
    this.historyDays,
  });

  bool get canWrite => create || edit || delete;

  factory FeatureAccess.fromMap(Map<String, dynamic> map) {
    return FeatureAccess(
      view: map['view'] as bool? ?? true,
      create: map['create'] as bool? ?? true,
      edit: map['edit'] as bool? ?? true,
      delete: map['delete'] as bool? ?? false,
      historyDays: map['historyDays'] as int?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'view': view,
      'create': create,
      'edit': edit,
      'delete': delete,
      if (historyDays != null) 'historyDays': historyDays,
    };
  }

  FeatureAccess copyWith({
    bool? view,
    bool? create,
    bool? edit,
    bool? delete,
    Object? historyDays = _sentinel,
  }) {
    return FeatureAccess(
      view: view ?? this.view,
      create: create ?? this.create,
      edit: edit ?? this.edit,
      delete: delete ?? this.delete,
      historyDays:
          identical(historyDays, _sentinel) ? this.historyDays : historyDays as int?,
    );
  }

  static const _sentinel = Object();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FeatureAccess &&
          runtimeType == other.runtimeType &&
          view == other.view &&
          create == other.create &&
          edit == other.edit &&
          delete == other.delete &&
          historyDays == other.historyDays;

  @override
  int get hashCode =>
      Object.hash(view, create, edit, delete, historyDays);

  @override
  String toString() =>
      'FeatureAccess(view: $view, create: $create, edit: $edit, delete: $delete, historyDays: $historyDays)';
}

class WorkspacePermissionsV2 {
  final FeatureAccess transactions;
  final FeatureAccess goals;
  final FeatureAccess budgets;
  final FeatureAccess loans;
  final FeatureAccess scheduled;
  final FeatureAccess reports;
  final FeatureAccess activityLogs;
  final bool viewAmounts;
  final bool exportData;
  final bool inviteMembers;
  final bool manageMembers;

  const WorkspacePermissionsV2({
    this.transactions = const FeatureAccess(),
    this.goals = const FeatureAccess(),
    this.budgets = const FeatureAccess(),
    this.loans = const FeatureAccess(),
    this.scheduled = const FeatureAccess(),
    this.reports = const FeatureAccess(view: true, create: false, edit: false, delete: false),
    this.activityLogs = const FeatureAccess(view: true, create: false, edit: false, delete: false),
    this.viewAmounts = true,
    this.exportData = false,
    this.inviteMembers = false,
    this.manageMembers = false,
  });

  factory WorkspacePermissionsV2.fromMap(Map<String, dynamic> map) {
    return WorkspacePermissionsV2(
      transactions: map['transactions'] != null
          ? FeatureAccess.fromMap(map['transactions'] as Map<String, dynamic>)
          : const FeatureAccess(),
      goals: map['goals'] != null
          ? FeatureAccess.fromMap(map['goals'] as Map<String, dynamic>)
          : const FeatureAccess(),
      budgets: map['budgets'] != null
          ? FeatureAccess.fromMap(map['budgets'] as Map<String, dynamic>)
          : const FeatureAccess(),
      loans: map['loans'] != null
          ? FeatureAccess.fromMap(map['loans'] as Map<String, dynamic>)
          : const FeatureAccess(),
      scheduled: map['scheduled'] != null
          ? FeatureAccess.fromMap(map['scheduled'] as Map<String, dynamic>)
          : const FeatureAccess(),
      reports: map['reports'] != null
          ? FeatureAccess.fromMap(map['reports'] as Map<String, dynamic>)
          : const FeatureAccess(view: true, create: false, edit: false, delete: false),
      activityLogs: map['activityLogs'] != null
          ? FeatureAccess.fromMap(map['activityLogs'] as Map<String, dynamic>)
          : const FeatureAccess(view: true, create: false, edit: false, delete: false),
      viewAmounts: map['viewAmounts'] as bool? ?? true,
      exportData: map['exportData'] as bool? ?? false,
      inviteMembers: map['inviteMembers'] as bool? ?? false,
      manageMembers: map['manageMembers'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'transactions': transactions.toMap(),
      'goals': goals.toMap(),
      'budgets': budgets.toMap(),
      'loans': loans.toMap(),
      'scheduled': scheduled.toMap(),
      'reports': reports.toMap(),
      'activityLogs': activityLogs.toMap(),
      'viewAmounts': viewAmounts,
      'exportData': exportData,
      'inviteMembers': inviteMembers,
      'manageMembers': manageMembers,
    };
  }

  WorkspacePermissionsV2 merge(WorkspacePermissionsV2 overrides) {
    return WorkspacePermissionsV2(
      transactions: overrides.transactions,
      goals: overrides.goals,
      budgets: overrides.budgets,
      loans: overrides.loans,
      scheduled: overrides.scheduled,
      reports: overrides.reports,
      activityLogs: overrides.activityLogs,
      viewAmounts: overrides.viewAmounts,
      exportData: overrides.exportData,
      inviteMembers: overrides.inviteMembers,
      manageMembers: overrides.manageMembers,
    );
  }

  WorkspacePermissionsV2 copyWith({
    FeatureAccess? transactions,
    FeatureAccess? goals,
    FeatureAccess? budgets,
    FeatureAccess? loans,
    FeatureAccess? scheduled,
    FeatureAccess? reports,
    FeatureAccess? activityLogs,
    bool? viewAmounts,
    bool? exportData,
    bool? inviteMembers,
    bool? manageMembers,
  }) {
    return WorkspacePermissionsV2(
      transactions: transactions ?? this.transactions,
      goals: goals ?? this.goals,
      budgets: budgets ?? this.budgets,
      loans: loans ?? this.loans,
      scheduled: scheduled ?? this.scheduled,
      reports: reports ?? this.reports,
      activityLogs: activityLogs ?? this.activityLogs,
      viewAmounts: viewAmounts ?? this.viewAmounts,
      exportData: exportData ?? this.exportData,
      inviteMembers: inviteMembers ?? this.inviteMembers,
      manageMembers: manageMembers ?? this.manageMembers,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkspacePermissionsV2 &&
          runtimeType == other.runtimeType &&
          transactions == other.transactions &&
          goals == other.goals &&
          budgets == other.budgets &&
          loans == other.loans &&
          scheduled == other.scheduled &&
          reports == other.reports &&
          activityLogs == other.activityLogs &&
          viewAmounts == other.viewAmounts &&
          exportData == other.exportData &&
          inviteMembers == other.inviteMembers &&
          manageMembers == other.manageMembers;

  @override
  int get hashCode => Object.hash(
        transactions,
        goals,
        budgets,
        loans,
        scheduled,
        reports,
        activityLogs,
        viewAmounts,
        exportData,
        inviteMembers,
        manageMembers,
      );

  @override
  String toString() =>
      'WorkspacePermissionsV2(transactions: $transactions, goals: $goals, budgets: $budgets, loans: $loans, scheduled: $scheduled, reports: $reports, activityLogs: $activityLogs, viewAmounts: $viewAmounts, exportData: $exportData, inviteMembers: $inviteMembers, manageMembers: $manageMembers)';
}

class RolePresets {
  RolePresets._();

  static const owner = WorkspacePermissionsV2(
    transactions: FeatureAccess(delete: true),
    goals: FeatureAccess(delete: true),
    budgets: FeatureAccess(delete: true),
    loans: FeatureAccess(delete: true),
    scheduled: FeatureAccess(delete: true),
    reports: FeatureAccess(view: true, create: false, edit: false, delete: false),
    activityLogs: FeatureAccess(view: true, create: false, edit: false, delete: false),
    viewAmounts: true,
    exportData: true,
    inviteMembers: true,
    manageMembers: true,
  );

  static const admin = WorkspacePermissionsV2(
    transactions: FeatureAccess(delete: true, historyDays: 365),
    goals: FeatureAccess(delete: true),
    budgets: FeatureAccess(delete: true),
    loans: FeatureAccess(delete: true),
    scheduled: FeatureAccess(delete: true),
    reports: FeatureAccess(view: true, create: false, edit: false, delete: false),
    activityLogs: FeatureAccess(view: true, create: false, edit: false, delete: false),
    viewAmounts: true,
    exportData: true,
    inviteMembers: true,
    manageMembers: false,
  );

  static const editor = WorkspacePermissionsV2(
    transactions: FeatureAccess(edit: false, delete: false, historyDays: 90),
    goals: FeatureAccess(delete: false),
    budgets: FeatureAccess(edit: false, delete: false),
    loans: FeatureAccess(edit: false, delete: false),
    scheduled: FeatureAccess(edit: false, delete: false),
    reports: FeatureAccess(view: true, create: false, edit: false, delete: false),
    activityLogs: FeatureAccess(view: true, create: false, edit: false, delete: false),
    viewAmounts: true,
    exportData: false,
    inviteMembers: true,
    manageMembers: false,
  );

  static const viewer = WorkspacePermissionsV2(
    transactions: FeatureAccess(
      view: true, create: false, edit: false, delete: false, historyDays: 30,
    ),
    goals: FeatureAccess(view: true, create: false, edit: false, delete: false),
    budgets: FeatureAccess(view: true, create: false, edit: false, delete: false),
    loans: FeatureAccess(view: true, create: false, edit: false, delete: false),
    scheduled: FeatureAccess(view: true, create: false, edit: false, delete: false),
    reports: FeatureAccess(view: true, create: false, edit: false, delete: false),
    activityLogs: FeatureAccess(view: true, create: false, edit: false, delete: false),
    viewAmounts: false,
    exportData: false,
    inviteMembers: false,
    manageMembers: false,
  );

  static WorkspacePermissionsV2 forRole(String role) {
    switch (role) {
      case 'owner':
        return owner;
      case 'admin':
        return admin;
      case 'editor':
        return editor;
      case 'viewer':
        return viewer;
      default:
        return viewer;
    }
  }
}

class WorkspaceLimits {
  final String plan;
  final int maxMembers;
  final bool enableCustomPermissions;
  final bool enableTimeScoping;
  final bool enableAmountMasking;
  final bool enableExport;

  const WorkspaceLimits._({
    required this.plan,
    required this.maxMembers,
    required this.enableCustomPermissions,
    required this.enableTimeScoping,
    required this.enableAmountMasking,
    required this.enableExport,
  });

  static const free = WorkspaceLimits._(
    plan: 'free',
    maxMembers: 2,
    enableCustomPermissions: false,
    enableTimeScoping: false,
    enableAmountMasking: false,
    enableExport: false,
  );

  static const premium = WorkspaceLimits._(
    plan: 'premium',
    maxMembers: 50,
    enableCustomPermissions: true,
    enableTimeScoping: true,
    enableAmountMasking: true,
    enableExport: true,
  );

  factory WorkspaceLimits.fromPlan(bool isPremium) {
    return isPremium ? premium : free;
  }

  bool canInviteMore(int currentMemberCount) => currentMemberCount < maxMembers;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkspaceLimits &&
          runtimeType == other.runtimeType &&
          plan == other.plan &&
          maxMembers == other.maxMembers &&
          enableCustomPermissions == other.enableCustomPermissions &&
          enableTimeScoping == other.enableTimeScoping &&
          enableAmountMasking == other.enableAmountMasking &&
          enableExport == other.enableExport;

  @override
  int get hashCode =>
      Object.hash(plan, maxMembers, enableCustomPermissions, enableTimeScoping, enableAmountMasking, enableExport);

  @override
  String toString() =>
      'WorkspaceLimits(plan: $plan, maxMembers: $maxMembers, enableCustomPermissions: $enableCustomPermissions, enableTimeScoping: $enableTimeScoping, enableAmountMasking: $enableAmountMasking, enableExport: $enableExport)';
}
