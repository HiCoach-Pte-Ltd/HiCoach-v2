import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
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
    this.icon,
    this.lead,
    this.title,
    this.sub,
    required this.list,
  });

  final IconData? icon;
  final Widget? lead;

  /// Null when the short sentence is the title itself.
  final String? title;

  /// Stays under the title, above the names.
  final String? sub;
  final LongList list;

  @override
  State<LongListRow> createState() => _LongListRowState();
}

class _LongListRowState extends State<LongListRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final under = [
      ?widget.sub,
      if (_open) ...list.all else if (widget.title != null) list.short,
    ];
    return HcListRow(
      icon: widget.icon,
      lead: widget.lead,
      title: widget.title ?? list.short,
      sub: under.isEmpty ? null : under.join('\n'),
      expanded: _open,
      onTap: () => setState(() => _open = !_open),
      trailing: ExcludeSemantics(
        child: Icon(
          _open ? Symbols.expand_less_rounded : Symbols.expand_more_rounded,
          color: context.colors.grey,
        ),
      ),
    );
  }
}
