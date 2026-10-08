import 'package:flutter/material.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/theme.dart';

class ScheduleRideScreen extends StatefulWidget {
  const ScheduleRideScreen({super.key});

  @override
  State<ScheduleRideScreen> createState() => _ScheduleRideScreenState();
}

class _ScheduleRideScreenState extends State<ScheduleRideScreen> {
  DateTime _selectedDate = DateTime.now();
  TimeOfDay? _selectedTime;
  late List<TimeOfDay> _slots;

  @override
  void initState() {
    super.initState();
    _recomputeSlots();
  }

  void _recomputeSlots() {
    final now = DateTime.now();
    final isToday = _isSameDay(_selectedDate, now);

    var start = const TimeOfDay(hour: 0, minute: 0);
    if (isToday) {
      // Round up to the next half-hour slot.
      final minute = now.minute < 30 ? 30 : 0;
      final hour = now.minute < 30 ? now.hour : now.hour + 1;
      start = TimeOfDay(hour: hour % 24, minute: minute);
    }

    final slots = <TimeOfDay>[];
    var h = start.hour;
    var m = start.minute;
    while (h < 24) {
      slots.add(TimeOfDay(hour: h, minute: m));
      if (m == 0) {
        m = 30;
      } else {
        m = 0;
        h += 1;
      }
    }

    _slots = slots;
    if (_slots.isEmpty) {
      _selectedTime = null;
    } else if (_selectedTime == null || !_slots.contains(_selectedTime)) {
      _selectedTime = _slots.first;
    }
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _formatTime(TimeOfDay t) {
    final hour12 = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    final minute = t.minute.toString().padLeft(2, '0');
    final period = t.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour12:$minute $period';
  }

  String _formatDate(DateTime d) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[d.month - 1]} ${d.day}, ${d.year}';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 60)),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _recomputeSlots();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('Schedule a Delivery')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TextField(
                  decoration: InputDecoration(
                    labelText: 'Pickup location',
                    hintText: 'Where from?',
                  ),
                ),
                const SizedBox(height: 8),
                const TextField(
                  decoration: InputDecoration(
                    labelText: 'Delivery destination',
                    hintText: 'Where to send it?',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  readOnly: true,
                  controller:
                      TextEditingController(text: _formatDate(_selectedDate)),
                  onTap: _pickDate,
                  decoration: const InputDecoration(
                    labelText: 'Select Date',
                    hintText: 'Pick a date',
                    suffixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Select Delivery Time',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                if (_slots.isEmpty)
                  const Text(
                    'No more delivery times available today. Pick another date.',
                    style: TextStyle(color: AppTheme.muted, fontSize: 13),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _slots
                        .map((t) => ChoiceChip(
                              label: Text(_formatTime(t)),
                              selected: t == _selectedTime,
                              selectedColor: AppTheme.primarySoft,
                              backgroundColor: AppTheme.surfaceSubtle,
                              labelStyle: TextStyle(
                                color: t == _selectedTime
                                    ? AppTheme.primaryDark
                                    : AppTheme.text,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                              onSelected: (_) {
                                setState(() => _selectedTime = t);
                              },
                            ))
                        .toList(),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _selectedTime == null
                ? null
                : () => Navigator.pushNamed(context, '/ride-select'),
            child: const Text('Continue to Delivery Selection'),
          ),
        ],
      ),
    );
  }
}
