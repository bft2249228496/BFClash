import 'dart:convert';
import 'dart:io';

void main() {
  final root = Directory('lib/views/proxies/airport_strings');
  final languages = <String, Map<String, dynamic>>{
    for (final lang in ['en', 'zh_CN', 'ja', 'ru'])
      lang.split('_').first:
          jsonDecode(File('${root.path}/intl_$lang.arb').readAsStringSync())
              as Map<String, dynamic>,
  };
  final output = StringBuffer(
    '// Generated from the adjacent ARB files by tool/generate_airport_strings.dart.\nclass MeterText {\n  const MeterText(this.language);\n  final String language;\n',
  );
  for (final key in languages['en']!.keys) {
    output.writeln('  String get $key => switch (language) {');
    for (final lang in ['zh', 'ja', 'ru', 'en']) {
      final value = languages[lang]![key] as String;
      final encoded = jsonEncode(value);
      final literal =
          "'${encoded.substring(1, encoded.length - 1).replaceAll("'", r"\'")}'"
              .replaceAll(r'$', r'\$');
      output.writeln("    ${lang == 'en' ? '_' : "'$lang'"} => $literal,");
    }
    output.writeln('  };');
  }
  final file = File('${root.path}/meter_text.dart')
    ..writeAsStringSync('${output.toString()}}\n');
  Process.runSync(Platform.resolvedExecutable, ['format', file.path]);
}
