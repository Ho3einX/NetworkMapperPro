/// RFC 4180 CSV writer. Values starting with = + - @ are prefixed with a quote so the
/// file cannot trigger formula execution when opened in a spreadsheet (CSV injection).
String toCsv(List<List<Object?>> rows) {
  String cell(Object? v) {
    var s = v == null ? '' : '$v';
    if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
    if (s.contains(RegExp(r'[",\n\r]'))) s = '"${s.replaceAll('"', '""')}"';
    return s;
  }

  return '${rows.map((r) => r.map(cell).join(',')).join('\r\n')}\r\n';
}
