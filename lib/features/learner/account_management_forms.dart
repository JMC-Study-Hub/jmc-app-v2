part of 'account_support_page.dart';

class _AccountProfileForm extends StatefulWidget {
  const _AccountProfileForm({
    required this.profile,
    required this.busy,
    required this.onSave,
    required this.onCancel,
  });

  final AccountProfile profile;
  final bool busy;
  final ValueChanged<ProfileUpdateRequest> onSave;
  final VoidCallback onCancel;

  @override
  State<_AccountProfileForm> createState() => _AccountProfileFormState();
}

class _AccountProfileFormState extends State<_AccountProfileForm> {
  late final _first = TextEditingController(text: widget.profile.firstName);
  late final _last = TextEditingController(text: widget.profile.lastName);
  late final _display = TextEditingController(text: widget.profile.displayName);
  String? _error;

  void _submit() {
    if (widget.busy) return;
    final profile = widget.profile;
    final first = _changedName(_first.text, profile.firstName);
    final last = _changedName(_last.text, profile.lastName);
    final display = _changedName(_display.text, profile.displayName);
    if (first == null && last == null && display == null) {
      setState(() => _error = 'Change at least one name to save.');
      return;
    }
    final ProfileUpdateRequest request;
    try {
      request = ProfileUpdateRequest(
        firstName: first,
        lastName: last,
        displayName: display,
      );
    } on ArgumentError {
      setState(
        () => _error =
            'Edited names must be nonempty and fit within 100 UTF-8 bytes.',
      );
      return;
    }
    setState(() => _error = null);
    widget.onSave(request);
  }

  String? _changedName(String value, String original) {
    final trimmed = value.trim();
    return value == original || trimmed == original ? null : trimmed;
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _display.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (label, controller) in [
        ('First name', _first),
        ('Last name', _last),
        ('Display name', _display),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: TextField(
            controller: controller,
            enabled: !widget.busy,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: label),
          ),
        ),
      if (_error case final error?)
        Semantics(liveRegion: true, child: Text(error)),
      FilledButton(
        onPressed: widget.busy ? null : _submit,
        child: const Text('Save profile'),
      ),
      TextButton(
        onPressed: widget.busy ? null : widget.onCancel,
        child: const Text('Cancel'),
      ),
    ],
  );
}

class _AccountPasswordForm extends StatefulWidget {
  const _AccountPasswordForm({
    required this.busy,
    required this.onChange,
    required this.onCancel,
  });

  final bool busy;
  final ValueChanged<PasswordChangeRequest> onChange;
  final VoidCallback onCancel;

  @override
  State<_AccountPasswordForm> createState() => _AccountPasswordFormState();
}

class _AccountPasswordFormState extends State<_AccountPasswordForm> {
  final _previous = TextEditingController();
  final _new = TextEditingController();
  final _confirmation = TextEditingController();
  final _visible = <String>{};
  String? _error;

  void _submit() {
    if (widget.busy) return;
    if (_previous.text.isEmpty) {
      setState(() => _error = 'Enter your current password.');
      return;
    }
    if (_new.text.runes.length < 8) {
      setState(
        () => _error = 'Use at least eight characters for your new password.',
      );
      return;
    }
    if (_new.text != _confirmation.text) {
      setState(() => _error = 'The new passwords must match.');
      return;
    }
    final PasswordChangeRequest request;
    try {
      request = PasswordChangeRequest(
        previousPassword: _previous.text,
        newPassword: _new.text,
        passwordConfirmation: _confirmation.text,
      );
    } on ArgumentError {
      setState(() => _error = 'Use at most 4,096 UTF-8 bytes per password.');
      return;
    }
    _previous.clear();
    _new.clear();
    _confirmation.clear();
    setState(() {
      _visible.clear();
      _error = null;
    });
    FocusScope.of(context).unfocus();
    widget.onChange(request);
  }

  @override
  void dispose() {
    _previous.dispose();
    _new.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      const Text('You’ll need to sign in again after changing your password.'),
      for (final (label, controller) in [
        ('Current password', _previous),
        ('New password', _new),
        ('Confirm new password', _confirmation),
      ])
        TextField(
          controller: controller,
          enabled: !widget.busy,
          obscureText: !_visible.contains(label),
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: IconButton(
              tooltip:
                  '${_visible.contains(label) ? "Hide" : "Show"} ${label.toLowerCase()}',
              icon: Icon(
                _visible.contains(label)
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: widget.busy
                  ? null
                  : () => setState(() {
                      if (!_visible.remove(label)) _visible.add(label);
                    }),
            ),
          ),
        ),
      if (_error case final error?)
        Semantics(liveRegion: true, child: Text(error)),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: widget.busy ? null : widget.onCancel,
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: widget.busy ? null : _submit,
              child: const Text('Update password'),
            ),
          ],
        ),
      ),
    ],
  );
}
