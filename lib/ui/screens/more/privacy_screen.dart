import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/enums.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/time_utils.dart';
import '../../../data/companion_repository.dart';
import '../../../data/fastapi_client.dart';
import '../../../data/settings_store.dart';
import '../../../providers/providers.dart';
import '../../actions.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/source_icons.dart';

class PrivacyScreen extends ConsumerStatefulWidget {
  const PrivacyScreen({super.key});

  @override
  ConsumerState<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends ConsumerState<PrivacyScreen> {
  late final TextEditingController _name;
  late final TextEditingController _api;
  late final TextEditingController _sbUrl;
  late final TextEditingController _sbKey;
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _demo = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _name = TextEditingController(text: s.displayName);
    _api = TextEditingController(text: s.apiBaseUrl);
    _sbUrl = TextEditingController(text: s.supabaseUrl);
    _sbKey = TextEditingController(text: s.supabaseAnonKey);
    ref.read(ingestionProvider).demoLoaded().then((v) {
      if (mounted) setState(() => _demo = v);
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _api, _sbUrl, _sbKey, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() fn, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
      if (done != null && mounted) showToast(context, done);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    } on Object {
      if (mounted) showToast(context, 'That did not work. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
      ref.read(dataVersionProvider.notifier).bump();
    }
  }

  Future<bool> _confirm(String title, String body, {String action = 'Continue', bool danger = false}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.sheet,
        title: Text(title, style: AppText.display(20)),
        content: Text(body, style: AppText.body(14, color: AppColors.body)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(action, style: TextStyle(color: danger ? AppColors.danger : AppColors.ink))),
        ],
      ),
    );
    return ok == true;
  }

  // ----------------------------------------------------------------- sources

  Future<void> _toggleSource(String source, bool on) async {
    final ing = ref.read(ingestionProvider);
    if (!on) {
      await _guard(() => ing.disconnect(source));
      return;
    }
    final agree = await _confirm(
      'Connect ${Sources.label(source)}?',
      '${Sources.reason(source)}\n\nIt is read on this device only. You can turn it off or delete what it contributed at any time.',
      action: 'Allow',
    );
    if (!agree) return;
    await _guard(() async {
      final status = await ing.connect(source);
      if (!mounted) return;
      switch (status) {
        case 'granted':
          showToast(context, '${Sources.label(source)} connected.');
        case 'unsupported':
          showToast(context, 'This build cannot read ${Sources.label(source).toLowerCase()}. Try the demo day instead.');
        case 'permanently_denied':
          showToast(context, 'Permission is blocked. Enable it in system settings.');
        default:
          showToast(context, 'Permission was not granted.');
      }
    });
  }

  Future<void> _purge(String source) async {
    final ok = await _confirm(
      'Delete everything from ${Sources.label(source)}?',
      'All signals this source contributed are deleted from this device and the timeline is rebuilt without them.',
      action: 'Delete',
      danger: true,
    );
    if (ok) await _guard(() => ref.read(ingestionProvider).purgeSource(source), done: 'Deleted.');
  }

  // ------------------------------------------------------------------- cloud

  Future<void> _saveCloud({bool? enabled, bool? syncText}) async {
    final cur = ref.read(settingsProvider);
    await ref.read(settingsProvider.notifier).update(cur.copyWith(
          displayName: _name.text.trim(),
          apiBaseUrl: _api.text.trim(),
          supabaseUrl: _sbUrl.text.trim(),
          supabaseAnonKey: _sbKey.text.trim(),
          cloudEnabled: enabled ?? cur.cloudEnabled,
          syncSignalText: syncText ?? cur.syncSignalText,
        ));
  }

  Future<void> _setCloud(bool on) async {
    if (on) {
      if (_api.text.trim().isEmpty) {
        showToast(context, 'Enter your server address first.');
        return;
      }
      final ok = await _confirm(
        'Turn on cloud mode?',
        'The app will send evidence nodes you are asking about (labels and times, not files) to your own server for phrasing and conversation. Everything it returns is checked on this device. You can switch it off at any time.',
        action: 'Turn on',
      );
      if (!ok) return;
    }
    await _guard(() => _saveCloud(enabled: on));
  }

  Future<void> _signIn({required bool create}) async {
    final s = ref.read(settingsProvider);
    if (!s.authConfigured && (_sbUrl.text.trim().isEmpty || _sbKey.text.trim().isEmpty)) {
      showToast(context, 'Enter the sign-in service details first.');
      return;
    }
    await _saveCloud();
    final cur = ref.read(settingsProvider);
    final auth = ref.read(authServiceProvider);
    await _guard(() async {
      if (create) {
        await auth.signUp(cur.supabaseUrl, cur.supabaseAnonKey, _email.text.trim(), _password.text);
      } else {
        await auth.signIn(cur.supabaseUrl, cur.supabaseAnonKey, _email.text.trim(), _password.text);
      }
      _password.clear();
    }, done: create ? 'Account created. Check your email if confirmation is required.' : 'Signed in.');
  }

  Future<void> _syncNow() async {
    final api = ref.read(apiClientProvider);
    if (api == null) {
      showToast(context, 'Turn on cloud mode first.');
      return;
    }
    await _guard(() async {
      final n = await ref.read(syncServiceProvider).syncRecent(api, ref.read(settingsProvider));
      if (mounted) showToast(context, 'Synced $n events.');
    });
  }

  Future<void> _wipeCloud() async {
    final api = ref.read(apiClientProvider);
    if (api == null) {
      showToast(context, 'Turn on cloud mode first.');
      return;
    }
    final ok = await _confirm('Delete the cloud copy?', 'Everything mirrored to your server is deleted. Data on this device is kept.', action: 'Delete', danger: true);
    if (ok) await _guard(() => api.wipeCloud(), done: 'Cloud copy deleted.');
  }

  // -------------------------------------------------------------------- data

  Future<void> _forgetDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: ref.read(selectedDayProvider),
      firstDate: DateTime(now.year - 3),
      lastDate: now,
      helpText: 'Forget which day?',
    );
    if (picked == null || !mounted) return;
    final ok = await _confirm('Forget ${TimeUtils.longDay(picked)}?', 'Every signal and event from that day is deleted and will not return on the next scan.', action: 'Forget', danger: true);
    if (!ok) return;
    await _guard(() async {
      final t0 = TimeUtils.toEpoch(TimeUtils.dayStart(picked));
      final t1 = TimeUtils.toEpoch(TimeUtils.nextDay(picked));
      await ref.read(graphRepositoryProvider).forgetDay(t0, t1);
    }, done: 'Day forgotten.');
  }

  Future<void> _export() async {
    await _guard(() async {
      final data = await ref.read(graphRepositoryProvider).exportAll();
      await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)));
    }, done: 'Export copied to the clipboard.');
  }

  Future<void> _wipeAll() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.sheet,
        title: Text('Wipe everything?', style: AppText.display(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('This deletes every signal, event, note and memory on this device, and your sign-in. It cannot be undone. Type DELETE to confirm.', style: AppText.body(14, color: AppColors.body)),
            const SizedBox(height: 12),
            AppTextField(controller: c, hint: 'DELETE'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(c.text.trim() == 'DELETE'), child: const Text('Wipe', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    c.dispose();
    if (ok != true) return;
    await _guard(() async {
      final api = ref.read(apiClientProvider);
      if (api != null) {
        try {
          await api.wipeCloud();
        } on ApiException {
          // Continue: the local wipe must always succeed.
        }
      }
      await ref.read(authServiceProvider).signOut();
      await ref.read(appDatabaseProvider).wipe();
      await ref.read(settingsProvider.notifier).update(const AppSettings());
      ref.read(selectedDayProvider.notifier).set(DateTime.now());
      if (mounted) setState(() => _demo = false);
    }, done: 'Everything was deleted.');
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final statuses = ref.watch(sourceStatusProvider).value ?? const <String, String>{};
    final counts = ref.watch(sourceCountsProvider).value ?? const <String, int>{};
    final email = ref.watch(signedInEmailProvider).value;
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: RoundIconButton(icon: Icons.arrow_back_rounded, color: Colors.transparent, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
        title: Text('PRIVACY', style: AppText.display(20)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 40 + bottom),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: AppColors.black, borderRadius: BorderRadius.circular(28)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.lock_rounded, color: AppColors.coral, size: 18),
                  const SizedBox(width: 8),
                  Text(settings.cloudEnabled ? 'CLOUD MODE ON' : 'LOCAL ONLY', style: AppText.label(11.5, color: AppColors.coral)),
                ]),
                const SizedBox(height: 10),
                Text(settings.cloudEnabled ? 'Your server helps with phrasing.' : 'Everything stays on this device.', style: AppText.display(22, color: AppColors.white, height: 1.1)),
                const SizedBox(height: 8),
                Text(
                  settings.cloudEnabled
                      ? 'Only evidence labels and times you ask about are sent, to your own server. Files, photos and raw audio never leave the phone.'
                      : 'The database is encrypted with a key held in the device keystore. No account, no upload.',
                  style: AppText.body(13.5, color: AppColors.white.withValues(alpha: 0.78), height: 1.45),
                ),
              ],
            ),
          ),
          const SectionHeader('You'),
          AppTextField(
            controller: _name,
            hint: 'Your first name',
            fill: AppColors.white,
            suffix: IconButton(icon: const Icon(Icons.check_rounded), tooltip: 'Save name', onPressed: () => _guard(() => _saveCloud(), done: 'Saved.')),
          ),
          const SectionHeader('Sources'),
          for (final s in Sources.connectable) _sourceRow(s, statuses[s] ?? 'denied', counts[s] ?? 0),
          const SectionHeader('Demo data'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('A seeded day (Thursday 19 Nov 2026) plus three earlier Thursdays, with planted conflicts and a gap to infer. All synthetic.', style: AppText.body(13, color: AppColors.body)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (!_demo)
                    PillButton(label: 'Load demo data', dense: true, color: AppColors.coral, busy: _busy, onTap: () => _guard(() async {
                          await AppActions.loadDemo(ref);
                          if (mounted) setState(() => _demo = true);
                        }, done: 'Demo data loaded.'))
                  else
                    PillButton(label: 'Remove demo data', dense: true, outlined: true, onTap: () => _guard(() async {
                          await AppActions.clearDemo(ref);
                          if (mounted) setState(() => _demo = false);
                        }, done: 'Demo data removed.')),
                ]),
              ],
            ),
          ),
          const SectionHeader('Cloud mode'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(child: Text('Use my own server', style: AppText.body(15, weight: FontWeight.w700))),
                  AppSwitch(value: settings.cloudEnabled, onChanged: _busy ? null : _setCloud),
                ]),
                Text('Off by default. Adds conversation with advisors and nicer phrasing. Every answer is re-checked on this device.', style: AppText.body(12.5, color: AppColors.body)),
                const SizedBox(height: 14),
                AppTextField(controller: _api, hint: 'Server address, e.g. https://api.example.com', keyboard: TextInputType.url),
                const SizedBox(height: 10),
                AppTextField(controller: _sbUrl, hint: 'Sign-in service URL', keyboard: TextInputType.url),
                const SizedBox(height: 10),
                AppTextField(controller: _sbKey, hint: 'Sign-in public key'),
                const SizedBox(height: 10),
                PillButton(label: 'Save', dense: true, outlined: true, onTap: () => _guard(() => _saveCloud(), done: 'Saved.')),
                const Divider(height: 28),
                if (email != null) ...[
                  Row(children: [
                    const Icon(Icons.verified_user_rounded, size: 18, color: AppColors.teal),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Signed in as $email', style: AppText.body(13.5, weight: FontWeight.w600))),
                    TextButton(onPressed: () => _guard(() => ref.read(authServiceProvider).signOut(), done: 'Signed out.'), child: const Text('Sign out')),
                  ]),
                ] else ...[
                  AppTextField(controller: _email, hint: 'Email', keyboard: TextInputType.emailAddress),
                  const SizedBox(height: 10),
                  AppTextField(controller: _password, hint: 'Password', obscure: true),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    PillButton(label: 'Sign in', dense: true, busy: _busy, onTap: () => _signIn(create: false)),
                    PillButton(label: 'Create account', dense: true, outlined: true, onTap: () => _signIn(create: true)),
                  ]),
                ],
                const Divider(height: 28),
                Row(children: [
                  Expanded(child: Text('Include note and signal text when syncing', style: AppText.body(13.5, weight: FontWeight.w600))),
                  AppSwitch(value: settings.syncSignalText, onChanged: _busy ? null : (v) => _guard(() => _saveCloud(syncText: v))),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  PillButton(label: 'Sync now', dense: true, icon: Icons.cloud_upload_rounded, onTap: settings.cloudEnabled ? _syncNow : null),
                  PillButton(label: 'Delete cloud copy', dense: true, outlined: true, color: AppColors.danger, onTap: settings.cloudEnabled ? _wipeCloud : null),
                ]),
              ],
            ),
          ),
          const SectionHeader('Your data'),
          _action(Icons.event_busy_rounded, 'Forget a day', 'Delete a whole day and keep it from returning', _forgetDay),
          _action(Icons.ios_share_rounded, 'Export everything', 'Copy all data, labelled by provenance, as JSON', _export),
          _action(Icons.visibility_rounded, 'What the companion read', 'Every time an advisor or answer used your events', () => showAppSheet<void>(context, (_) => const _AuditSheet(), full: true)),
          _action(Icons.delete_forever_rounded, 'Wipe everything', 'Delete all data on this device', _wipeAll, danger: true),
        ],
      ),
    );
  }

  Widget _sourceRow(String source, String status, int count) {
    final on = status == 'on';
    final blocked = status == 'permanently_denied' || status == 'unsupported';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(color: AppColors.tile, shape: BoxShape.circle),
              child: Icon(iconForSource(source), size: 19, color: AppColors.ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(Sources.label(source), style: AppText.body(15, weight: FontWeight.w700)),
                Text(
                  switch (status) {
                    'on' => count > 0 ? 'On · $count signals' : 'On',
                    'unsupported' => 'Not available in this build',
                    'permanently_denied' => 'Blocked in system settings',
                    _ => 'Off',
                  },
                  style: AppText.body(12, color: AppColors.mute, weight: FontWeight.w600),
                ),
              ]),
            ),
            AppSwitch(value: on, onChanged: (_busy || blocked) ? null : (v) => _toggleSource(source, v)),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 8),
            child: Text(Sources.reason(source), style: AppText.body(12.5, color: AppColors.body)),
          ),
          if (count > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => _purge(source), child: Text('Delete what ${Sources.label(source).toLowerCase()} added', style: const TextStyle(color: AppColors.danger))),
            ),
        ],
      ),
    );
  }

  Widget _action(IconData icon, String title, String subtitle, VoidCallback onTap, {bool danger = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Icon(icon, color: danger ? AppColors.danger : AppColors.ink),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: AppText.body(15, weight: FontWeight.w700, color: danger ? AppColors.danger : AppColors.ink)),
                    Text(subtitle, style: AppText.body(12.5, color: AppColors.body)),
                  ]),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.mute),
              ]),
            ),
          ),
        ),
      );
}

class _AuditSheet extends ConsumerWidget {
  const _AuditSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(auditLogProvider).value ?? const <AuditEntry>[];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
          child: Row(children: [
            Expanded(child: Text('What the companion read', style: AppText.display(20))),
            TextButton(
              onPressed: () async {
                await ref.read(companionRepositoryProvider).clearAudit();
                ref.read(dataVersionProvider.notifier).bump();
              },
              child: const Text('Clear'),
            ),
          ]),
        ),
        Expanded(
          child: log.isEmpty
              ? const EmptyState(title: 'Nothing yet', message: 'Each time an answer or advisor uses your events, it is listed here.', icon: Icons.visibility_off_rounded)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  itemCount: log.length,
                  itemBuilder: (context, i) {
                    final e = log[i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.tool, style: AppText.mono(12.5, color: AppColors.ink)),
                        Text(e.detail, style: AppText.body(13.5, color: AppColors.body), maxLines: 2, overflow: TextOverflow.ellipsis),
                        Text('${TimeUtils.shortDay(TimeUtils.toDate(e.t))} ${TimeUtils.hhmm(e.t)} · ${e.eventIds.length} items', style: AppText.mono(11.5)),
                      ]),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
