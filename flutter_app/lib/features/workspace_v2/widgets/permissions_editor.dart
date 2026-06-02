import 'package:flutter/material.dart';
import '../../../core/theme/colors.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../models/permissions.dart';

class PermissionsEditor extends StatefulWidget {
  final WorkspacePermissionsV2 initialPermissions;
  final ValueChanged<WorkspacePermissionsV2> onChanged;
  final bool enabled;

  const PermissionsEditor({
    super.key,
    required this.initialPermissions,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  State<PermissionsEditor> createState() => _PermissionsEditorState();
}

class _PermissionsEditorState extends State<PermissionsEditor> {
  late WorkspacePermissionsV2 _perms;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _perms = widget.initialPermissions;
  }

  void _update(WorkspacePermissionsV2 updated) {
    setState(() => _perms = updated);
    widget.onChanged(updated);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: widget.enabled ? () => setState(() => _expanded = !_expanded) : () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Granular Permissions are a PRO MAX feature. Upgrade to unlock.'),
                backgroundColor: AppColors.primaryColor,
              ),
            );
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: widget.enabled ? AppColors.surface : AppColors.surface.withOpacity(0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: widget.enabled ? AppColors.border.withOpacity(0.3) : AppColors.border.withOpacity(0.1)),
            ),
            child: Row(
              children: [
                Icon(widget.enabled ? PhosphorIcons.shieldCheck() : PhosphorIcons.lockKey(), 
                  color: widget.enabled ? AppColors.primaryColor : AppColors.textMuted, size: 20),
                const SizedBox(width: 12),
                Text('Customize Permissions',
                    style: TextStyle(
                        color: widget.enabled ? AppColors.textMain : AppColors.textMuted,
                        fontWeight: FontWeight.w800,
                        fontSize: 14)),
                if (!widget.enabled) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.primaryColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text('PRO', style: TextStyle(color: AppColors.primaryColor, fontSize: 9, fontWeight: FontWeight.w900)),
                  ),
                ],
                const Spacer(),
                if (widget.enabled)
                  Icon(
                    _expanded ? PhosphorIcons.caretUp() : PhosphorIcons.caretDown(),
                    color: AppColors.textMuted,
                    size: 18,
                  ),
              ],
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 16),
          _buildSection('Transactions', _perms.transactions, (v) => _update(_perms.copyWith(transactions: v))),
          const SizedBox(height: 12),
          _buildSection('Goals', _perms.goals, (v) => _update(_perms.copyWith(goals: v))),
          const SizedBox(height: 12),
          _buildSection('Budgets', _perms.budgets, (v) => _update(_perms.copyWith(budgets: v))),
          const SizedBox(height: 12),
          _buildSection('Loans', _perms.loans, (v) => _update(_perms.copyWith(loans: v))),
          const SizedBox(height: 12),
          _buildSection('Scheduled', _perms.scheduled, (v) => _update(_perms.copyWith(scheduled: v))),
          const SizedBox(height: 12),
          _buildSection('Reports', _perms.reports, (v) => _update(_perms.copyWith(reports: v)), 
            allowedActions: ['View']),
          const SizedBox(height: 12),
          _buildSection('Activity Logs', _perms.activityLogs, (v) => _update(_perms.copyWith(activityLogs: v)), 
            allowedActions: ['View']),
          const SizedBox(height: 16),
          _buildGlobalToggles(),
        ],
      ],
    );
  }

  Widget _buildSection(String label, FeatureAccess access, ValueChanged<FeatureAccess> onChanged, {List<String>? allowedActions}) {
    final actions = allowedActions ?? ['View', 'Create', 'Edit', 'Delete'];
    
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgDeep,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w800,
                  fontSize: 13)),
          const SizedBox(height: 8),
          Row(
            children: [
              if (actions.contains('View'))
                _ToggleChip(
                  label: 'View',
                  value: access.view,
                  enabled: widget.enabled,
                  onChanged: (v) => onChanged(access.copyWith(view: v)),
                ),
              if (actions.contains('Create')) ...[
                const SizedBox(width: 6),
                _ToggleChip(
                  label: 'Create',
                  value: access.create,
                  enabled: widget.enabled,
                  onChanged: (v) => onChanged(access.copyWith(create: v)),
                ),
              ],
              if (actions.contains('Edit')) ...[
                const SizedBox(width: 6),
                _ToggleChip(
                  label: 'Edit',
                  value: access.edit,
                  enabled: widget.enabled,
                  onChanged: (v) => onChanged(access.copyWith(edit: v)),
                ),
              ],
              if (actions.contains('Delete')) ...[
                const SizedBox(width: 6),
                _ToggleChip(
                  label: 'Delete',
                  value: access.delete,
                  enabled: widget.enabled,
                  onChanged: (v) => onChanged(access.copyWith(delete: v)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGlobalToggles() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgDeep,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Global Permissions',
              style: TextStyle(
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w800,
                  fontSize: 13)),
          const SizedBox(height: 8),
          _SwitchRow(
            label: 'View monetary amounts',
            value: _perms.viewAmounts,
            enabled: widget.enabled,
            onChanged: (v) => _update(_perms.copyWith(viewAmounts: v)),
          ),
          _SwitchRow(
            label: 'Invite new members',
            value: _perms.inviteMembers,
            enabled: widget.enabled,
            onChanged: (v) => _update(_perms.copyWith(inviteMembers: v)),
          ),
          _SwitchRow(
            label: 'Export data',
            value: _perms.exportData,
            enabled: widget.enabled,
            onChanged: (v) => _update(_perms.copyWith(exportData: v)),
          ),
        ],
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  final String label;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _ToggleChip({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? () => onChanged(!value) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: value ? AppColors.primaryColor.withOpacity(0.15) : AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: value ? AppColors.primaryColor : AppColors.border.withOpacity(0.3),
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: value ? AppColors.primaryColor : AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String label;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(
                color: AppColors.textMain,
                fontWeight: FontWeight.w600,
                fontSize: 13)),
        Switch(
          value: value,
          onChanged: enabled ? onChanged : null,
          activeColor: AppColors.primaryColor,
        ),
      ],
    );
  }
}
