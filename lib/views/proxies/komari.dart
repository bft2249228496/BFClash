import 'dart:async';
import 'package:bfclash/common/common.dart';
import 'package:bfclash/common/komari.dart';
import 'package:bfclash/common/komari_settings.dart';
import 'package:material_ui/material_ui.dart';

class KomariPage extends StatefulWidget {
  const KomariPage({super.key, required this.providers});
  final List<String> providers;
  @override
  State<KomariPage> createState() => _KomariPageState();
}

class _KomariPageState extends State<KomariPage> {
  final address = TextEditingController();
  final store = MonitorSettings();
  String origin = '';
  List<KomariUsage> rows = [];
  Map<String, dynamic> overrides = {};
  bool busy = true, failed = false, empty = false;
  Timer? clock;

  @override
  void initState() {
    super.initState();
    _load();
    clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _load() async {
    try {
      origin = await store.address();
      if (!mounted) return;
      address.text = origin;
      if (origin.isNotEmpty) {
        overrides = await store.settings(origin);
        rows = await store.snapshot(origin);
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _read({bool full = false}) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      failed = false;
      empty = false;
    });
    try {
      final uri = komariOrigin(address.text);
      final same = uri.origin == origin;
      final fresh = await readKomari(uri, cached: full || !same ? [] : rows);
      if (!mounted) return;
      if (fresh.isEmpty) {
        empty = true;
        return;
      }
      final settings = await store.settings(uri.origin);
      await store.remember(uri.origin, fresh);
      if (!mounted) return;
      origin = uri.origin;
      address.text = origin;
      overrides = settings;
      rows = fresh;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _forget() async {
    final l = context.appLocalizations;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.komariForget),
        content: Text(origin),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await store.forget(origin);
      if (!mounted) return;
      address.clear();
      origin = '';
      rows = [];
      overrides = {};
      empty = false;
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _edit(KomariUsage row) async {
    final l = context.appLocalizations;
    String? label = overrides[row.id]?['label'];
    final initial = row.rule(overrides[row.id]?['rule'])?.$1.value ?? '';
    String value = initial;
    final form = GlobalKey<FormState>();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) {
        void finish(bool automatic) {
          if (!automatic && form.currentState?.validate() != true) return;
          Navigator.pop(ctx, <String, String>{
            if (!automatic && value.trim().isNotEmpty) 'rule': value.trim(),
            if (label != null) 'label': label!,
          });
        }

        return AlertDialog(
          scrollable: true,
          title: Text(row.name),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: initial,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l.kmRule,
                    hintText: '12@17:18Z',
                  ),
                  validator: (s) =>
                      (s ?? '').isNotEmpty && ResetRule.parse(s ?? '') == null
                      ? '12@17:18Z'
                      : null,
                  onChanged: (s) => value = s,
                ),
                const SizedBox(height: 8),
                Text(l.kmHint, style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: label ?? '',
                  isExpanded: true,
                  decoration: InputDecoration(labelText: l.kmLink),
                  items: [
                    DropdownMenuItem(value: '', child: Text(l.kmSame)),
                    for (final p in {...widget.providers, ?label})
                      DropdownMenuItem(
                        value: p,
                        child: Text(p, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => label = v == '' ? null : v,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.cancel),
            ),
            TextButton(onPressed: () => finish(true), child: Text(l.kmAuto)),
            FilledButton(onPressed: () => finish(false), child: Text(l.save)),
          ],
        );
      },
    );
    if (!mounted || result == null) return;
    final next = {...overrides, row.id: result};
    if (result.isEmpty) next.remove(row.id);
    setState(() => busy = true);
    try {
      await store.save(origin, next);
      overrides = next;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    clock?.cancel();
    address.dispose();
    super.dispose();
  }

  String? _linked(KomariUsage r) {
    final manual = overrides[r.id]?['label'] as String?;
    if (manual != null) return manual;
    return widget.providers.contains(r.name) &&
            rows.where((a) => a.name == r.name).length == 1
        ? r.name
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final theme = Theme.of(context);
    int rank(KomariUsage r) {
      final pos = widget.providers.indexOf(_linked(r) ?? '');
      return pos < 0 ? widget.providers.length : pos;
    }

    final sorted = [...rows]..sort((a, b) => rank(a).compareTo(rank(b)));
    return Scaffold(
      appBar: AppBar(
        title: Text(l.komariUsage),
        actions: [
          if (origin.isNotEmpty)
            IconButton(
              onPressed: busy ? null : _forget,
              tooltip: l.komariForget,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: address,
              enabled: !busy,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              onSubmitted: (_) => _read(full: true),
              decoration: const InputDecoration(
                labelText: 'Komari HTTPS',
                hintText: 'https://monitor.example.com',
              ),
            ),
            const SizedBox(height: 8),
            Text(l.komariNotice, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : () => _read(full: true),
                  icon: const Icon(Icons.sync),
                  label: Text(l.kmSync),
                ),
                FilledButton.icon(
                  onPressed: busy ? null : () => _read(),
                  icon: const Icon(Icons.refresh),
                  label: Text(l.refresh),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (failed)
              Text(
                l.komariError,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            if (empty) Text(l.komariEmpty),
            if (sorted.isNotEmpty)
              Text(origin, style: theme.textTheme.labelMedium),
            for (final r in sorted) _tile(r),
          ],
        ),
      ),
    );
  }

  Widget _tile(KomariUsage r) {
    final l = context.appLocalizations;
    final theme = Theme.of(context);
    final now = DateTime.now();
    final rule = r.rule(overrides[r.id]?['rule']);
    final expiry = r.expiry?.toLocal();
    final next = rule?.$1.next(now).toLocal();
    final ratio = r.used / r.limit;
    final label = _linked(r);
    String gib(int n) => (n / 1073741824).toStringAsFixed(2);
    String duration(Duration d) =>
        '${d.inDays}${l.kmDays} ${d.inHours % 24}${l.kmHours}';
    String stamp(DateTime d) => d.toString().substring(0, 16);
    final source = switch (rule?.$2) {
      'manual' => l.kmManual,
      'tag' => l.kmTag,
      _ => l.kmEstimate,
    };
    final end = r.longTerm
        ? l.kmLong
        : expiry == null || expiry.year < 2000
        ? l.kmUnknown
        : !expiry.isAfter(now)
        ? l.kmExpired
        : '${duration(expiry.difference(now))} · ${stamp(expiry).substring(0, 10)}';
    return Card(
      key: ValueKey(r.id),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (label != null)
                  const Padding(
                    padding: EdgeInsets.only(right: 5),
                    child: Icon(Icons.link, size: 18),
                  ),
                Expanded(
                  child: Text(r.name, style: theme.textTheme.titleMedium),
                ),
                Text('${(ratio * 100).toStringAsFixed(1)}%'),
                IconButton(
                  onPressed: busy ? null : () => _edit(r),
                  tooltip: l.edit,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
              ],
            ),
            if (label != null && label != r.name) Text(label),
            LinearProgressIndicator(
              value: ratio.clamp(0, 1),
              color: ratio >= .9 ? theme.colorScheme.error : null,
            ),
            const SizedBox(height: 8),
            Text('${gib(r.used)} / ${gib(r.limit)} GiB'),
            Text(
              '${l.kmLeft}  ${gib((r.limit - r.used).clamp(0, r.limit))} GiB',
              style: theme.textTheme.bodySmall,
            ),
            const Divider(),
            Text(
              '${l.kmReset}  ${next == null ? l.kmUnknown : duration(next.difference(now))}',
              style: theme.textTheme.titleSmall,
            ),
            if (next != null)
              Text(
                '${stamp(next)} · $source',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 6),
            Text(
              '${l.kmUptime}  ${r.uptime == null ? l.kmUnknown : duration(Duration(seconds: r.uptime!))}',
            ),
            Text('${l.kmExpiry}  $end'),
            const SizedBox(height: 6),
            Text(
              '${r.online ? '' : '${l.komariOffline} · '}${l.kmSaved}  ${stamp(r.time)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
