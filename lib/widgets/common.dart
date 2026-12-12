import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.subtitle});
  final String title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w800,
            color: AppColors.text,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle!, style: const TextStyle(color: AppColors.muted)),
        ],
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(
    this.title, {
    super.key,
    this.action,
    this.onTap,
    this.trailing,
  });
  final String title;
  final String? action;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10, top: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.text,
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        if (action != null) TextButton(onPressed: onTap, child: Text(action!)),
      ],
    ),
  );
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: padding, child: child),
  );
}

class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    required this.foreground,
  });
  final String label;
  final Color color;
  final Color foreground;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: foreground,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class AttendanceStatusPicker extends StatelessWidget {
  const AttendanceStatusPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.onUnmark,
  });
  final AttendanceStatus? value;
  final ValueChanged<AttendanceStatus> onChanged;
  final VoidCallback? onUnmark;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: AttendanceStatus.values
            .map(
              (status) => ChoiceChip(
                label: Text(status.label),
                selected: value == status,
                selectedColor: status.color,
                onSelected: (_) => onChanged(status),
              ),
            )
            .toList(),
      ),
      if (value != null && onUnmark != null)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: onUnmark,
            icon: const Icon(Icons.undo, size: 16),
            label: const Text('Clear status'),
          ),
        ),
    ],
  );
}

String timeLabel(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  final hour = h % 12 == 0 ? 12 : h % 12;
  return '$hour:${m.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
}

String weekdayName(int day) => const [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
][day - 1];

const List<String> months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String shortDate(DateTime d) => '${d.day}/${d.month}/${d.year}';
String defaultDateString(DateTime d) =>
    '${d.day} ${months[d.month - 1]}, ${d.year}';
