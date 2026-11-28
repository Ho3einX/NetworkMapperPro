import 'dart:typed_data';

enum DiffOp { equal, added, removed }

class DiffLine {
  const DiffLine(this.op, this.text);
  final DiffOp op;
  final String text;
  @override
  String toString() =>
      '${op == DiffOp.added
          ? '+'
          : op == DiffOp.removed
          ? '-'
          : ' '}$text';
}

/// Line-based diff (LCS) with common prefix/suffix trimming. Inputs larger than
/// [maxCells] in the middle section fall back to "all removed / all added" for that
/// section, so huge bodies can never freeze the UI.
List<DiffLine> diffLines(String a, String b, {int maxCells = 4000000}) {
  final x = a.split('\n');
  final y = b.split('\n');
  var start = 0;
  while (start < x.length && start < y.length && x[start] == y[start]) {
    start++;
  }
  var endX = x.length, endY = y.length;
  while (endX > start && endY > start && x[endX - 1] == y[endY - 1]) {
    endX--;
    endY--;
  }
  final out = <DiffLine>[for (var i = 0; i < start; i++) DiffLine(DiffOp.equal, x[i])];
  final mx = x.sublist(start, endX), my = y.sublist(start, endY);
  final n = mx.length, m = my.length;
  if ((n + 1) * (m + 1) > maxCells) {
    out
      ..addAll(mx.map((l) => DiffLine(DiffOp.removed, l)))
      ..addAll(my.map((l) => DiffLine(DiffOp.added, l)));
  } else {
    final w = m + 1;
    final t = Int32List((n + 1) * w);
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        t[i * w + j] = mx[i] == my[j]
            ? t[(i + 1) * w + j + 1] + 1
            : (t[(i + 1) * w + j] >= t[i * w + j + 1] ? t[(i + 1) * w + j] : t[i * w + j + 1]);
      }
    }
    var i = 0, j = 0;
    while (i < n && j < m) {
      if (mx[i] == my[j]) {
        out.add(DiffLine(DiffOp.equal, mx[i]));
        i++;
        j++;
      } else if (t[(i + 1) * w + j] >= t[i * w + j + 1]) {
        out.add(DiffLine(DiffOp.removed, mx[i++]));
      } else {
        out.add(DiffLine(DiffOp.added, my[j++]));
      }
    }
    while (i < n) {
      out.add(DiffLine(DiffOp.removed, mx[i++]));
    }
    while (j < m) {
      out.add(DiffLine(DiffOp.added, my[j++]));
    }
  }
  for (var i = endX; i < x.length; i++) {
    out.add(DiffLine(DiffOp.equal, x[i]));
  }
  return out;
}
