import 'package:bfclash/common/common.dart';
import 'package:bfclash/common/komari.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class KomariPage extends StatefulWidget {
  const KomariPage({super.key, required this.providers});
  final List<String> providers;
  @override
  State<KomariPage> createState() => _KomariPageState();
}

class _KomariPageState extends State<KomariPage> {
  static const key = 'komari.publicOrigin';
  final address = TextEditingController();
  List<KomariUsage>? rows;
  bool busy = true;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final stored = await SharedPreferencesAsync().getString(key);
      if (mounted) address.text = stored ?? '';
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _read({bool forget = false}) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      failed = false;
      rows = null;
    });
    try {
      final prefs = SharedPreferencesAsync();
      if (forget) {
        await prefs.remove(key);
        if (mounted) address.clear();
        return;
      }
      final origin = komariOrigin(address.text);
      final data = await readKomari(origin);
      if (!mounted) return;
      await prefs.setString(key, origin.origin);
      final rank = widget.providers;
      int order(KomariUsage row) =>
          rank.contains(row.name) ? rank.indexOf(row.name) : rank.length;
      data.sort((a, b) => order(a).compareTo(order(b)));
      rows = data;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.komariUsage)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(l.komariNotice),
            const SizedBox(height: 16),
            TextField(
              controller: address,
              enabled: !busy,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              onChanged: (_) => setState(() {
                rows = null;
                failed = false;
              }),
              onSubmitted: (_) => _read(),
              decoration: const InputDecoration(
                labelText: 'Komari HTTPS',
                hintText: 'https://monitor.example.com',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: busy ? null : () => _read(forget: true),
                  child: Text(l.komariForget),
                ),
                FilledButton.icon(
                  onPressed: busy ? null : () => _read(),
                  icon: const Icon(Icons.refresh),
                  label: Text(l.refresh),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (busy) const LinearProgressIndicator(),
            if (failed)
              Text(
                l.komariError,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            if (rows?.isEmpty ?? false) Text(l.komariEmpty),
            if (rows?.isNotEmpty ?? false)
              Text('${l.komariTotal} · GiB', style: theme.textTheme.labelLarge),
            for (final row in rows ?? const <KomariUsage>[]) _tile(row),
          ],
        ),
      ),
    );
  }

  Widget _tile(KomariUsage row) {
    final ratio = row.used / row.limit;
    final theme = Theme.of(context);
    String gib(int n) => (n / 1073741824).toStringAsFixed(2);
    final unique =
        widget.providers.contains(row.name) &&
        rows!.where((r) => r.name == row.name).length == 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (unique)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.link, size: 18),
                ),
              Expanded(
                child: Text(row.name, style: theme.textTheme.titleMedium),
              ),
              Text('${(ratio * 100).toStringAsFixed(1)}%'),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: ratio.clamp(0, 1),
            color: ratio >= .9 ? theme.colorScheme.error : null,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            children: [
              Text('${gib(row.used)} / ${gib(row.limit)} GiB'),
              Text(
                [
                  if (!row.online) context.appLocalizations.komariOffline,
                  row.time.toString().substring(0, 16),
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
