import 'package:flutter/material.dart';

import '../data/reference_data.dart';
import '../models/activity.dart';
import '../models/app_user.dart';
import '../services/activity_store.dart';
import '../services/activity_uploader.dart';
import '../services/api_client.dart';

/// The signed-in user's account: who they are, which reports the Package tab
/// shows them, what is on this phone, and changing the password or logging
/// out. Works offline from the details saved at sign-in; pull to refresh
/// gets them from the server.
class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.user,
    required this.store,
    required this.uploader,
    required this.sessionExpired,
    required this.onRefresh,
    required this.onChangePassword,
    required this.onLogout,
    this.visible = true,
  });

  final AppUser user;
  final ActivityStore store;
  final ActivityUploader uploader;

  /// The server refused the saved token: nothing is uploaded until the user
  /// signs in again.
  final bool sessionExpired;

  /// Gets the account's details from the server. Throws [ApiException].
  final Future<void> Function() onRefresh;

  /// Throws [ApiException] with a message for the user.
  final Future<void> Function(String currentPassword, String newPassword)
      onChangePassword;

  /// Signs out, after the user confirmed.
  final Future<void> Function() onLogout;

  /// Whether the tab is showing. The counts are read again each time it
  /// comes into view, since drafts change on the My reports tab.
  final bool visible;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  _Counts? _counts;

  AppUser get _user => widget.user;

  @override
  void initState() {
    super.initState();
    widget.uploader.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(ProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uploader != widget.uploader) {
      oldWidget.uploader.removeListener(_load);
      widget.uploader.addListener(_load);
    }
    if (widget.visible && !oldWidget.visible) _load();
  }

  @override
  void dispose() {
    widget.uploader.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await widget.store.load(_user.id);
    if (!mounted) return;
    setState(() => _counts = _Counts.of(all));
  }

  Future<void> _refresh() async {
    final counts = _load();
    try {
      await widget.onRefresh();
    } on ApiException catch (e) {
      _snack('Showing the details saved on this phone. ${e.message}');
    }
    await counts;
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _changePassword() async {
    final changed = await showDialog<bool>(
      context: context,
      // Typed passwords are not lost by a tap next to the dialog.
      barrierDismissible: false,
      builder: (_) =>
          _ChangePasswordDialog(onChangePassword: widget.onChangePassword),
    );
    if (changed == true) {
      _snack('Password changed. Use the new one next time you sign in.');
    }
  }

  Future<void> _logout() async {
    await _load();
    if (!mounted) return;
    final waiting = _counts?.waiting ?? 0;
    final kept = waiting == 0
        ? 'Your drafts stay on this phone and come back when you sign in '
            'again.'
        : '${waiting == 1 ? '1 report is' : '$waiting reports are'} still '
            'waiting to upload. They stay on this phone with your drafts and '
            'are sent after you sign in again.';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: Text('$kept The reports saved for the Package tab are '
            'deleted from this phone. Signing in needs an internet '
            'connection.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok == true) await widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          children: [
            _header(theme),
            _section(theme, 'Work area', _workArea(theme)),
            _section(theme, 'On this phone', _onThisPhone()),
            _section(theme, 'Account', _account(theme)),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: _logout,
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
                side: BorderSide(color: theme.colorScheme.error),
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.logout),
              label: const Text('Log out'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(ThemeData theme) {
    final name = _user.name.trim();
    final level = _user.userLevel;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: theme.colorScheme.primaryContainer,
              foregroundColor: theme.colorScheme.onPrimaryContainer,
              child: Text(
                name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                style: theme.textTheme.headlineSmall,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.titleLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    _user.email,
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (level != null) ...[
                    const SizedBox(height: 8),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        child: Text(
                          level,
                          style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSecondaryContainer),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(ThemeData theme, String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(
            title.toUpperCase(),
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      ],
    );
  }

  List<Widget> _workArea(ThemeData theme) {
    final package = _user.package;
    final code = _user.rmuCode;
    final all = _user.seesAllReports;
    final rmu = code == null ? null : _rmuName(code);
    final String rmuText;
    if (rmu != null) {
      rmuText = rmu == code ? code! : '$rmu ($code)';
    } else if (all) {
      rmuText = 'All RMUs';
    } else {
      rmuText = package == null ? 'Not set' : 'All RMUs in the package';
    }

    final String shows;
    if (all) {
      shows = 'As ${_user.userLevel}, the Package tab shows the reports of '
          'every package and RMU.';
    } else if (package == null) {
      shows = 'No package is set for this account, so the Package tab has '
          'nothing to show. Ask an admin to set one.';
    } else if (rmu == null) {
      shows = 'The Package tab shows the reports of every RMU in Package '
          '$package.';
    } else {
      shows = 'The Package tab shows the reports of Package $package · $rmu.';
    }

    return [
      _InfoRow(
        icon: Icons.workspaces_outline,
        label: 'Package',
        value: package != null
            ? 'Package $package'
            : all
                ? 'All packages'
                : 'Not set',
      ),
      _InfoRow(icon: Icons.place_outlined, label: 'RMU', value: rmuText),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline,
                size: 18, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                shows,
                style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// e.g. "Kuching" for "101". The server sends the name; older saved
  /// sessions may only have the code.
  String _rmuName(String code) =>
      _user.rmuName ?? rmuByCode(code)?.name ?? code;

  List<Widget> _onThisPhone() {
    final counts = _counts;
    final uploader = widget.uploader;
    final waiting = counts?.waiting ?? 0;
    Widget count(int? n) => Text(n?.toString() ?? '–',
        style: Theme.of(context).textTheme.titleMedium);
    return [
      ListTile(
        leading: const Icon(Icons.edit_note),
        title: const Text('Drafts'),
        trailing: count(counts?.drafts),
      ),
      if ((counts?.returned ?? 0) > 0)
        ListTile(
          leading: const Icon(Icons.assignment_return_outlined),
          title: const Text('Returned to correct'),
          trailing: count(counts?.returned),
        ),
      ListTile(
        leading: uploader.busy && waiting > 0
            ? const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              )
            : const Icon(Icons.cloud_upload_outlined),
        title: const Text('Waiting to upload'),
        subtitle: waiting == 0
            ? null
            : Text(uploader.busy
                ? 'Sending to the server…'
                : uploader.problem ??
                    'They are sent when the phone has internet.'),
        trailing: count(counts?.waiting),
      ),
      ListTile(
        leading: const Icon(Icons.cloud_done_outlined),
        title: const Text('Uploaded'),
        trailing: count(counts?.uploaded),
      ),
    ];
  }

  List<Widget> _account(ThemeData theme) {
    final expired = widget.sessionExpired;
    return [
      ListTile(
        leading: const Icon(Icons.key_outlined),
        title: const Text('Change password'),
        subtitle: Text(expired ? 'Sign in again first.' : 'Needs internet.'),
        trailing: const Icon(Icons.chevron_right),
        enabled: !expired,
        onTap: _changePassword,
      ),
      if (expired)
        ListTile(
          leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
          title: Text('Session expired',
              style: TextStyle(color: theme.colorScheme.error)),
          subtitle: const Text('Log out and sign in again to upload reports '
              'and see the Package tab.'),
        )
      else
        ListTile(
          leading: Icon(Icons.verified_user_outlined,
              color: theme.colorScheme.primary),
          title: const Text('Signed in'),
          subtitle: const Text('Your reports upload with this account.'),
        ),
    ];
  }
}

/// A label and its value on one line. A long value wraps instead of
/// pushing the label away.
class _InfoRow extends StatelessWidget {
  const _InfoRow(
      {required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 24, 14),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 16),
          Text(label, style: theme.textTheme.bodyLarge),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyLarge
                  ?.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// How many of the user's activities on this phone are in each state.
class _Counts {
  const _Counts({
    required this.drafts,
    required this.returned,
    required this.waiting,
    required this.uploaded,
  });

  factory _Counts.of(List<Activity> all) => _Counts(
        drafts: all.where((a) => a.isDraft).length,
        returned: all.where((a) => a.isReturned).length,
        waiting: all.where((a) => a.waitingToUpload).length,
        uploaded: all.where((a) => a.isUploaded && !a.isReturned).length,
      );

  final int drafts;
  final int returned;
  final int waiting;
  final int uploaded;
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.onChangePassword});

  final Future<void> Function(String currentPassword, String newPassword)
      onChangePassword;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  /// As the server asks (MIN_PASSWORD_LENGTH in the backend's routes/auth.js).
  static const minLength = 8;

  final _current = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final current = _current.text;
    final next = _new.text;
    final problem = current.isEmpty
        ? 'Enter your current password.'
        : next.length < minLength
            ? 'The new password needs at least $minLength characters.'
            : next == current
                ? 'The new password is the same as the current one.'
                : _again.text != next
                    ? 'The new passwords do not match.'
                    : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onChangePassword(current, next);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    InputDecoration field(String label, {String? helper}) =>
        InputDecoration(labelText: label, helperText: helper);
    return AlertDialog(
      title: const Text('Change password'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _current,
              enabled: !_busy,
              obscureText: !_show,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.next,
              decoration: field('Current password'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _new,
              enabled: !_busy,
              obscureText: !_show,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              decoration: field('New password',
                  helper: 'At least $minLength characters'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _again,
              enabled: !_busy,
              obscureText: !_show,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _busy ? null : _submit(),
              decoration: field('New password again'),
            ),
            CheckboxListTile(
              value: _show,
              onChanged: _busy ? null : (v) => setState(() => _show = v!),
              title: const Text('Show passwords'),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
            if (_error != null)
              Text(
                _error!,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Change'),
        ),
      ],
    );
  }
}
