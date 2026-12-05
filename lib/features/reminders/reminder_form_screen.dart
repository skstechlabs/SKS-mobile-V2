import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/api_service.dart';
import '../../core/widgets/form/app_form_field.dart';
import '../../core/widgets/form/app_submit_button.dart';
import '../../core/widgets/press_scale.dart';

class ReminderFormScreen extends StatefulWidget {
  final int? reminderId;

  const ReminderFormScreen({super.key, this.reminderId});

  @override
  State<ReminderFormScreen> createState() => _ReminderFormScreenState();
}

class _ReminderFormScreenState extends State<ReminderFormScreen> {
  final _formKey = GlobalKey<FormBuilderState>();
  final _apiService = ApiService();

  // Initial values read once a reminder is loaded for editing (Task 26.8:
  // `AppFormField` is controller-less — it registers under `name` in the
  // surrounding `FormBuilder` instead — so these simply seed the fields'
  // `initialValue` the same way `_titleController.text`/`_messageController.text`
  // used to).
  String _initialTitle = '';
  String _initialMessage = '';

  TimeOfDay _selectedTime = const TimeOfDay(hour: 6, minute: 0);
  final List<bool> _selectedDays = List.filled(7, false);
  bool _isLoading = false;
  bool _isSaving = false;

  final List<String> _dayNames = [
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat'
  ];

  @override
  void initState() {
    super.initState();
    if (widget.reminderId != null) {
      _loadReminder();
    }
  }

  Future<void> _loadReminder() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      final response = await _apiService.getReminders();

      if (response['success'] == true && mounted) {
        final reminders =
            List<Map<String, dynamic>>.from(response['reminders'] ?? []);
        final reminder = reminders.firstWhere(
          (r) => r['id'] == widget.reminderId,
          orElse: () => {},
        );

        if (reminder.isNotEmpty) {
          _initialTitle = reminder['title'] as String;
          _initialMessage = (reminder['message'] as String?) ?? '';

          final timeStr = reminder['reminderTime'] as String;
          // Handle ISO 8601 ("1970-01-01T06:30:00.000Z"), "HH:MM", or "HH:MM:SS"
          if (timeStr.contains('T')) {
            final dt = DateTime.parse(timeStr).toUtc();
            _selectedTime = TimeOfDay(hour: dt.hour, minute: dt.minute);
          } else {
            final parts = timeStr.split(':');
            _selectedTime = TimeOfDay(
              hour: int.parse(parts[0]),
              minute: int.parse(parts[1]),
            );
          }

          final days = List<int>.from(reminder['daysOfWeek'] as List);
          for (var day in days) {
            _selectedDays[day] = true;
          }
        }

        setState(() => _isLoading = false);
      } else if (mounted) {
        setState(() => _isLoading = false);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(response['message'] ?? 'Failed to load reminder'),
              backgroundColor: Colors.red,
            ),
          );
          context.pop();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Network error. Please check your connection.'),
            backgroundColor: Colors.red,
          ),
        );
        context.pop();
      }
    }
  }

  Future<void> _selectTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );

    if (time != null) {
      setState(() => _selectedTime = time);
    }
  }

  String _formatTime(TimeOfDay time) {
    // Backend requires strict HH:MM format (two digits each, 24-hour)
    // e.g. "06:00", "14:30" — NOT "6:00" or "6:00 AM"
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Future<void> _saveReminder() async {
    // Task 26.8: validation now runs through `FormBuilderState.saveAndValidate()`
    // (the `AppFormField`-registered "title"/"message" fields) instead of the
    // old plain `Form`'s `FormState.validate()` — the validators themselves
    // (required/3-200 chars for title, optional/max 500 for message) are
    // unchanged, so this alters nothing about what gets sent to the API.
    final formState = _formKey.currentState;
    if (formState == null || !formState.saveAndValidate()) return;

    if (!_selectedDays.contains(true)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one day'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if (!mounted) return;
    setState(() => _isSaving = true);

    try {
      final selectedDayIndices = <int>[];
      for (var i = 0; i < _selectedDays.length; i++) {
        if (_selectedDays[i]) selectedDayIndices.add(i);
      }

      final title = (formState.value['title'] as String? ?? '').trim();
      final messageText = (formState.value['message'] as String? ?? '').trim();
      final message = messageText.isEmpty ? null : messageText;

      final response = widget.reminderId == null
          ? await _apiService.createReminder(
              title: title,
              message: message,
              reminderTime: _formatTime(_selectedTime),
              daysOfWeek: selectedDayIndices,
            )
          : await _apiService.updateReminder(
              id: widget.reminderId!,
              title: title,
              message: message,
              reminderTime: _formatTime(_selectedTime),
              daysOfWeek: selectedDayIndices,
            );

      if (mounted) setState(() => _isSaving = false);

      if (response['success'] == true && mounted) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(widget.reminderId == null
                  ? 'Reminder created successfully'
                  : 'Reminder updated successfully'),
              backgroundColor: Colors.green,
            ),
          );
          context.pop(true); // Return true to indicate success
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(response['message'] ?? 'Failed to save reminder'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Network error. Please check your connection.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => context.pop(),
        ),
        title:
            Text(widget.reminderId == null ? 'Add Reminder' : 'Edit Reminder'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: FormBuilder(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppFormField(
                      name: 'title',
                      label: 'Title',
                      initialValue: _initialTitle,
                      hintText: 'e.g., Morning Meditation',
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter a title';
                        }
                        if (value.trim().length < 3) {
                          return 'Title must be at least 3 characters';
                        }
                        if (value.trim().length > 200) {
                          return 'Title must be less than 200 characters';
                        }
                        return null;
                      },
                      maxLength: 200,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    const SizedBox(height: 16),
                    AppFormField(
                      name: 'message',
                      label: 'Message (Optional)',
                      initialValue: _initialMessage,
                      hintText: 'e.g., Time for your daily meditation',
                      maxLines: 3,
                      maxLength: 500,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Time',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: _isSaving ? null : _selectTime,
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          border: Border.all(
                              color: _isSaving
                                  ? Colors.grey
                                  : Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(4),
                          color: _isSaving ? Colors.grey.shade100 : null,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.access_time,
                                color: _isSaving ? Colors.grey : null),
                            const SizedBox(width: 16),
                            Text(
                              _selectedTime.format(context),
                              style: TextStyle(
                                fontSize: 16,
                                color: _isSaving ? Colors.grey : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Repeat on',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: List.generate(7, (index) {
                        // Card-appearance entrance: fade + slide-in,
                        // staggered per chip (Requirement 8.1 — card
                        // appearances; 8.2 — ≤600ms per animation). Press
                        // feedback via `PressScale` (Requirement 8.1 —
                        // button presses) is purely visual and does not
                        // interfere with `FilterChip`'s own `onSelected`.
                        return PressScale(
                          child: FilterChip(
                            label: Text(_dayNames[index]),
                            selected: _selectedDays[index],
                            onSelected: _isSaving
                                ? null
                                : (selected) {
                                    setState(
                                        () => _selectedDays[index] = selected);
                                  },
                          ),
                        )
                            // Task 29.6 (Requirement 8.7): non-essential,
                            // so while reduce-motion is enabled both the
                            // delay and duration collapse to zero — the
                            // chip appears in its final state immediately
                            // instead of fading/sliding in.
                            .animate()
                            .fadeIn(
                                delay: MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : (40 * index).ms,
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : 250.ms)
                            .slideY(
                                begin: 0.2,
                                end: 0,
                                delay: MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : (40 * index).ms,
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : 250.ms,
                                curve: Curves.easeOut);
                      }),
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: AppSubmitButton(
                        // Wraps the exact, unmodified `_saveReminder()` logic
                        // (Requirement 11.4/11.11 — same `_apiService.createReminder`/
                        // `updateReminder` call, same payload). `AppSubmitButton`
                        // only gates *when* it can be invoked again (Req 11.8/11.9).
                        onSubmit: _saveReminder,
                        label: widget.reminderId == null
                            ? 'Create Reminder'
                            : 'Update Reminder',
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
