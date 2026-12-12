import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';

class StatusSegmentedControl extends StatelessWidget {
  const StatusSegmentedControl({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final AttendanceStatus? selected;
  final ValueChanged<AttendanceStatus> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = <_Option>[
      const _Option(
        status: AttendanceStatus.present,
        label: 'Present',
        icon: Icons.check_rounded,
        fill: AppColors.primarySoft,
        foreground: AppColors.primary,
      ),
      const _Option(
        status: AttendanceStatus.absent,
        label: 'Absent',
        icon: Icons.close_rounded,
        fill: AppColors.absent,
        foreground: AppColors.absentText,
      ),
      const _Option(
        status: AttendanceStatus.off,
        label: 'Off',
        icon: Icons.remove_rounded,
        fill: AppColors.off,
        foreground: AppColors.text,
      ),
      const _Option(
        status: AttendanceStatus.dutyLeave,
        label: 'Duty',
        icon: Icons.assignment_turned_in_outlined,
        fill: AppColors.duty,
        foreground: AppColors.dutyText,
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: _Segment(
                option: option,
                selected: selected == option.status,
                onTap: () => onChanged(option.status),
              ),
            ),
        ],
      ),
    );
  }
}

class _Option {
  const _Option({
    required this.status,
    required this.label,
    required this.icon,
    required this.fill,
    required this.foreground,
  });

  final AttendanceStatus status;
  final String label;
  final IconData icon;
  final Color fill;
  final Color foreground;
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final _Option option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: selected ? option.fill : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  option.icon,
                  size: 18,
                  color: selected ? option.foreground : AppColors.muted,
                ),
                const SizedBox(height: 3),
                Text(
                  option.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: selected ? option.foreground : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
