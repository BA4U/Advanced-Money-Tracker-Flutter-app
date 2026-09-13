import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme/colors.dart';

Future<T?> showOptionPickerSheet<T>({
  required BuildContext context,
  required String title,
  required List<T> options,
  required T? selected,
  required String Function(T) labelBuilder,
  IconData Function(T)? iconBuilder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) => _OptionPickerSheet<T>(
      title: title,
      options: options,
      selected: selected,
      labelBuilder: labelBuilder,
      iconBuilder: iconBuilder,
    ),
  );
}

class _OptionPickerSheet<T> extends StatelessWidget {
  final String title;
  final List<T> options;
  final T? selected;
  final String Function(T) labelBuilder;
  final IconData Function(T)? iconBuilder;

  const _OptionPickerSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.labelBuilder,
    this.iconBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 24),
          Text(title,
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textMain,
                  letterSpacing: -0.5)),
          const SizedBox(height: 20),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: options.length,
              itemBuilder: (context, index) {
                final option = options[index];
                final isSelected = option == selected;
                final icon = iconBuilder?.call(option);
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: AppColors.primaryColor
                        .withOpacity(isSelected ? 0.1 : 0),
                    border: Border.all(
                        color: isSelected
                            ? AppColors.primaryColor
                            : AppColors.border.withOpacity(0.3),
                        width: 1.5),
                  ),
                  child: ListTile(
                    onTap: () => Navigator.pop(context, option),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    leading: icon == null
                        ? null
                        : Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.primaryColor
                                  : AppColors.primaryColor.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(icon,
                                color:
                                    isSelected ? Colors.white : AppColors.primaryColor,
                                size: 18),
                          ),
                    title: Text(labelBuilder(option),
                        style: TextStyle(
                            fontWeight:
                                isSelected ? FontWeight.w900 : FontWeight.w700,
                            color: AppColors.textMain,
                            fontSize: 14)),
                    trailing: isSelected
                        ? Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill),
                            color: AppColors.primaryColor, size: 20)
                        : null,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
