import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:go_router/go_router.dart';
import '../../core/repositories/reminder_repository.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/reminder_storage_service.dart';
import '../../core/widgets/form/app_form_field.dart';
import '../../core/widgets/form/app_submit_button.dart';
import '../../core/widgets/press_scale.dart';
import '../../core/widgets/bottom_chrome.dart';

class ReminderFormScreen extends StatefulWidget {
  final int? reminderId;

  /// Injectable for tests; defaults to a repository over the app singletons.
  final ReminderRepository? repository;

  const ReminderFormScreen({super.key, this.reminderId, this.repository});

  @override
  State<ReminderFormScreen> createState() => _ReminderFormScreenState();
}

class _ReminderFormScreenState extends State<ReminderFormScreen> {
  final _formKey = GlobalKey<FormBuilderState>();
  late final ReminderRepository _repository =
      widget.repository ?? ReminderRepository();
  final _storage = ReminderStorageService();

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

  /// Load the reminder being edited from on-device storage. Instant, and it
  /// cannot fail on auth the way the old `getReminders()` scan did (every
  /// reminders call is rejected with 401 INVALID_TOKEN).
  Future<void> _loadReminder() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    await _storage.initialize();
    final reminder = _storage.byId(widget.reminderId!);
    if (!mounted) return;

    if (reminder == null) {
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: _snackContent(Icons.error_outline,
              DesignTokens.of(context).colors.error,
              context.tr('error_unknown')),
        ),
      );
      context.pop();
      return;
    }

    _initialTitle = reminder['title'] as String;
    _initialMessage = (reminder['message'] as String?) ?? '';

    // Stored rows are always wall clock ("HH:MM" or "HH:MM:SS") — any server
    // ISO instant is converted by `ReminderStorageService.toWallClock`.
    final parts = (reminder['reminderTime'] as String).split(':');
    _selectedTime = TimeOfDay(
      hour: int.parse(parts[0]),
      minute: int.parse(parts[1]),
    );

    final days = List<int>.from(reminder['daysOfWeek'] as List);
    for (var day in days) {
      _selectedDays[day] = true;
    }

    setState(() => _isLoading = false);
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
        SnackBar(
          content: _snackContent(Icons.warning_amber_rounded,
              DesignTokens.of(context).colors.warning,
              'Please select at least one day'),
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

      // Local-first: the repository stores and schedules the reminder on this
      // device before it tells the server, so saving cannot fail because the
      // server rejected the token (every /api/reminders call currently answers
      // 401 INVALID_TOKEN).
      final mutation = widget.reminderId == null
          ? await _repository.create(
              title: title,
              message: message,
              reminderTime: _formatTime(_selectedTime),
              daysOfWeek: selectedDayIndices,
            )
          : await _repository.edit(
              widget.reminderId!,
              title: title,
              message: message,
              clearMessage: message == null,
              reminderTime: _formatTime(_selectedTime),
              daysOfWeek: selectedDayIndices,
            );

      if (!mounted) return;
      setState(() => _isSaving = false);

      if (mutation.reminder == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(Icons.error_outline,
                DesignTokens.of(context).colors.error,
                context.tr('error_unknown')),
          ),
        );
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: _snackContent(
              Icons.check_circle_outline,
              DesignTokens.of(context).colors.success,
              context.tr(widget.reminderId == null
                  ? 'reminder_created'
                  : 'reminder_updated')),
        ),
      );
      context.pop(true); // Return true to indicate success
    } catch (e) {
      debugPrint('\u274c Error saving reminder: $e');
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(Icons.error_outline,
                DesignTokens.of(context).colors.error,
                context.tr('error_unknown')),
          ),
        );
      }
    }
  }

  /// A snackbar's content row.
  ///
  /// These used to paint their own red/orange/green plate under the themed
  /// `snackBarTheme` content color. They now take the themed plate and
  /// carry their severity in a leading [icon] tinted with the matching
  /// status token.
  Widget _snackContent(IconData icon, Color tint, String message) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: tint),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => context.pop(),
        ),
        title: Text(context
            .tr(widget.reminderId == null ? 'add_reminder' : 'edit_reminder')),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16)
                  .copyWith(bottom: 16 + bottomContentInset(context)),
              child: FormBuilder(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppFormField(
                      name: 'title',
                      label: context.tr('title'),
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
                      label: context.tr('message_optional'),
                      initialValue: _initialMessage,
                      hintText: 'e.g., Time for your daily meditation',
                      maxLines: 3,
                      maxLength: 500,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      context.tr('time'),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: _isSaving ? null : _selectTime,
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          // `outline`, not `divider`: this border is the
                          // time field's only affordance, so the user has
                          // to see it in order to tap it.
                          border: Border.all(
                              color: _isSaving
                                  ? colors.divider
                                  : colors.outline),
                          borderRadius: BorderRadius.circular(4),
                          color: _isSaving ? colors.surfaceElevated : null,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.access_time,
                                color: _isSaving
                                    ? colors.onSurfaceMuted
                                    : colors.onSurface),
                            const SizedBox(width: 16),
                            Flexible(
                              child: Text(
                                _selectedTime.format(context),
                                style: TextStyle(
                                  fontSize: 16,
                                  color: _isSaving
                                      ? colors.onSurfaceMuted
                                      : colors.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      context.tr('repeat_on'),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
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
                        // (Requirement 11.4/11.11 — same payload, now written
                        // through `ReminderRepository` instead of straight to
                        // `ApiService`). `AppSubmitButton` only gates *when* it
                        // can be invoked again (Req 11.8/11.9).
                        onSubmit: _saveReminder,
                        label: context.tr(widget.reminderId == null
                            ? 'create_reminder'
                            : 'update_reminder'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
