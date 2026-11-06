class CategoryType {
  final String id;
  final String name;
  final String color;
  final String transactionType; // 'income' or 'expense'
  final String? icon;
  final double budgetLimit;

  CategoryType({
    required this.id,
    required this.name,
    required this.color,
    required this.transactionType,
    this.icon,
    this.budgetLimit = 0.0,
  });

  factory CategoryType.fromMap(Map<String, dynamic> map, String id) {
    return CategoryType(
      id: id,
      name: map['name'] as String? ?? '',
      color: map['color'] as String? ?? '#3B82F6',
      transactionType: map['transactionType'] as String? ?? 'expense',
      icon: map['icon'] as String?,
      budgetLimit: (map['budgetLimit'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'color': color,
      'transactionType': transactionType,
      'icon': icon,
      'budgetLimit': budgetLimit,
    };
  }

  static List<CategoryType> defaults(String workspaceId) {
    return [
      // Income
      CategoryType(id: 'default_salary', name: 'Salary', color: '#10B981', transactionType: 'income', icon: 'money'),
      CategoryType(id: 'default_freelance', name: 'Freelance', color: '#8B5CF6', transactionType: 'income', icon: 'briefcase'),
      CategoryType(id: 'default_other_inc', name: 'Other', color: '#64748B', transactionType: 'income', icon: 'tag'),

      // Expense
      CategoryType(id: 'default_food', name: 'Food', color: '#EF4444', transactionType: 'expense', icon: 'pizza'),
      CategoryType(id: 'default_need', name: 'Need', color: '#EF4444', transactionType: 'expense', icon: 'bag'),
      CategoryType(id: 'default_want', name: 'Want', color: '#F59E0B', transactionType: 'expense', icon: 'gameController'),
      CategoryType(id: 'default_invest', name: 'Investment', color: '#10B981', transactionType: 'expense', icon: 'chartLineUp'),
      CategoryType(id: 'default_shopping', name: 'Shopping', color: '#EC4899', transactionType: 'expense', icon: 'bag'),
      CategoryType(id: 'default_health', name: 'Healthcare', color: '#EF4444', transactionType: 'expense', icon: 'heart'),
      CategoryType(id: 'default_transport', name: 'Transport', color: '#3B82F6', transactionType: 'expense', icon: 'car'),

      // Goals
      CategoryType(id: 'default_personal', name: 'Personal', color: '#6366F1', transactionType: 'goal', icon: 'user'),
      CategoryType(id: 'default_financial', name: 'Financial', color: '#10B981', transactionType: 'goal', icon: 'chartLineUp'),
      CategoryType(id: 'default_savings', name: 'Savings', color: '#3B82F6', transactionType: 'goal', icon: 'piggyBank'),
      CategoryType(id: 'default_emergency', name: 'Emergency', color: '#EF4444', transactionType: 'goal', icon: 'heart'),

      // Scheduled
      CategoryType(id: 'default_rent', name: 'Rent', color: '#F59E0B', transactionType: 'scheduled', icon: 'house'),
      CategoryType(id: 'default_internet', name: 'Internet Bill', color: '#3B82F6', transactionType: 'scheduled', icon: 'lightning'),
      CategoryType(id: 'default_electricity', name: 'Electricity Bill', color: '#F59E0B', transactionType: 'scheduled', icon: 'lightning'),
      CategoryType(id: 'default_sub', name: 'Subscription', color: '#8B5CF6', transactionType: 'scheduled', icon: 'repeat'),

      // Loans
      CategoryType(id: 'default_ploan', name: 'Personal Loan', color: '#6366F1', transactionType: 'loan', icon: 'money'),
      CategoryType(id: 'default_hloan', name: 'Home Loan', color: '#3B82F6', transactionType: 'loan', icon: 'house'),
      CategoryType(id: 'default_vloan', name: 'Vehicle Loan', color: '#10B981', transactionType: 'loan', icon: 'car'),
      CategoryType(id: 'default_eloan', name: 'Education Loan', color: '#8B5CF6', transactionType: 'loan', icon: 'graduationCap'),
    ];
  }
}
