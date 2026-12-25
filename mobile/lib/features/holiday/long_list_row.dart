import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/list_row.dart';

/// Names too many to read as a sentence, in the API's words: [short] names
/// five "and 15 more", [all] has every one, a line each.
class LongList {
  const LongList({required this.short, required this.all});

  final String short;
  final List<String> all;

  /// `done.long[key]`; null when there are few, and from an older server: the
  /// API leaves out what isn't long.
  static LongList? of(Map<String, dynamic> done, String key) {
    if (done['long'] == null) return null;
    final long = jsonMap(done, 'long');
    if (!long.containsKey(key)) return null;
    final json = jsonMap(long, key);
    return LongList(
      short: jsonString(json, 'short'),
      all: jsonStrings(json, 'all'),
    );
  }
}

/// A list row that opens to every name of [list], one under another.
class LongListRow extends StatefulWidget {
  const LongListRow({
    super.key,
    required this.icon,
    this.title,
    this.sub,
    required this.list,
  });

  final IconData icon;

  /// Null when the short sentence is the title itself.
  final String? title;

  /// Under the title; the short sentence when null and there is a title.
  final String? sub;
  final LongList list;

  @override
  State<LongListRow> createState() => _LongListRowState();
}

class _LongListRowState extends State<LongListRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final list = widget.list;
    final row = HcListRow(
      icon: widget.icon,
      title: widget.title ?? list.short,
      sub: widget.sub ?? (widget.title == null ? null : list.short),
      expanded: _open,
      onTap: () => setState(() => _open = !_open),
      trailing: ExcludeSemantics(
        child: Icon(
          _open ? Symbols.expand_less_rounded : Symbols.expand_more_rounded,
          color: c.grey,
        ),
      ),
    );
    if (!_open) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Container(
          color: c.paper,
          // Under the row's words, clear of its icon.
          padding: const EdgeInsets.fromLTRB(68, 0, 16, HiCoachShape.space12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space8,
            children: [
              for (final line in list.all)
                Text(line, style: HiCoachText.label.copyWith(color: c.ink)),
            ],
          ),
        ),
      ],
    );
  }
}
