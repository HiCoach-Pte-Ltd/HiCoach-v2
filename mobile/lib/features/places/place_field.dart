import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/pressable.dart';
import 'place_models.dart';

/// A made-up id (a version 4 UUID) that groups one search's requests, so
/// Google bills them together.
String newPlaceSession() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')];
  String part(int from, int to) => hex.sublist(from, to).join();
  return '${part(0, 4)}-${part(4, 6)}-${part(6, 8)}-${part(8, 10)}-'
      '${part(10, 16)}';
}

/// What a place box holds: the words, the saved place they were picked as,
/// and the "Court or meeting point" line (spec, "Lesson places from Google
/// Maps, 8 Dec 2026"). Dispose it with the form.
class PlaceFieldController extends ChangeNotifier {
  PlaceFieldController({
    String name = '',
    String? placeId,
    String detail = '',
    String? address,
  }) : text = TextEditingController(text: name),
       detail = TextEditingController(text: detail),
       _placeId = placeId,
       _pickedName = placeId == null ? null : name.trim(),
       // An address belongs to a picked place only.
       _address = placeId == null ? null : address;

  final TextEditingController text;
  final TextEditingController detail;
  String? _placeId;
  String? _pickedName;
  String? _address;

  String get name => text.text.trim();
  String get detailText => detail.text.trim();

  /// The saved place, for as long as the words are the ones that were picked.
  /// Typing other words leaves a place that is only typed.
  String? get placeId =>
      _pickedName != null && _pickedName == name ? _placeId : null;

  /// The picked place's address, to show under the box.
  String? get address => placeId == null ? null : _address;

  void pick({required String placeId, required String name, String? address}) {
    _placeId = placeId;
    _pickedName = name.trim();
    _address = address;
    text.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );
    notifyListeners();
  }

  /// What a form sends: `location_name`, with `place_id` for a picked place
  /// and `location_detail` when the line is filled in.
  Map<String, dynamic> toJson() => {
    'location_name': name,
    'place_id': ?placeId,
    if (detailText.isNotEmpty) 'location_detail': detailText,
  };

  @override
  void dispose() {
    text.dispose();
    detail.dispose();
    super.dispose();
  }
}

/// The place box: type, then pick one of Google's suggestions, or one of the
/// coach's last places before typing anything. Under it, the optional
/// "Court or meeting point" line. The server decides whether a place that was
/// only typed is taken (it is while place search isn't working).
class HcPlaceField extends ConsumerStatefulWidget {
  const HcPlaceField({
    super.key,
    required this.controller,
    this.label = 'Place',
    this.withDetail = true,
    this.withRecent = true,
    this.onPick,
    this.enabled = true,
  });

  final PlaceFieldController controller;
  final String label;

  /// Off while the form it is on is being sent.
  final bool enabled;

  /// Takes the suggestion picked in [session] in place of saving it with
  /// `POST /api/v1/places`, and answers the id the controller keeps for it
  /// (a student's booking asks the coach's distance charge for its ticket).
  /// Throws an [ApiError] to say why it isn't taken.
  final Future<String> Function(PlaceSuggestion suggestion, String session)?
  onPick;

  /// The "Court or meeting point" line under the box. Off for a place that
  /// is no lesson's, such as where the coach's trips start.
  final bool withDetail;

  /// The coach's last lesson places, offered before anything is typed.
  final bool withRecent;

  @override
  ConsumerState<HcPlaceField> createState() => _HcPlaceFieldState();
}

class _HcPlaceFieldState extends ConsumerState<HcPlaceField> {
  /// How long typing must stop before Google is asked.
  static const _pause = Duration(milliseconds: 350);
  static const _minLetters = 3;

  Timer? _timer;
  String _session = newPlaceSession();
  List<PlaceSuggestion> _suggestions = const [];
  List<RecentPlace> _recent = const [];
  String _credit = 'Google Maps';
  bool _focused = false;
  bool _recentAsked = false;
  bool _picking = false;

  /// The words a search found nothing for.
  String? _nothingFor;

  /// Why searching or picking didn't work, in the server's words.
  String? _note;

  /// Place search itself isn't working: the note says to type the place, and
  /// isn't an error of the coach's.
  bool _searchDown = false;

  /// Counts searches, so an answer that arrives late is dropped.
  int _asked = 0;

  PlaceFieldController get _place => widget.controller;

  @override
  void initState() {
    super.initState();
    _place.addListener(_changed);
  }

  @override
  void didUpdateWidget(HcPlaceField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      _place.addListener(_changed);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _place.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _typed(String _) {
    _timer?.cancel();
    final typed = _place.name;
    setState(() {
      _suggestions = const [];
      _nothingFor = null;
      _note = null;
    });
    if (typed.length < _minLetters) return;
    _timer = Timer(_pause, () => _search(typed));
  }

  Future<void> _search(String typed) async {
    final asked = ++_asked;
    try {
      final json = await ref
          .read(apiClientProvider)
          // In the body, out of the address, which servers log: it can be a
          // home address.
          .post(
            '/api/v1/places/search',
            body: {'q': typed, 'session': _session},
            asks: true,
          );
      final found = PlaceSearch.fromJson(json);
      if (!mounted || asked != _asked || _place.name != typed) return;
      setState(() {
        _suggestions = found.suggestions;
        _recent = found.recent;
        _credit = found.credit;
        _nothingFor = found.suggestions.isEmpty ? typed : null;
      });
      _showAnswer();
    } on ApiError catch (e) {
      if (!mounted || asked != _asked) return;
      // With place search down the server takes the typed words as they are.
      setState(() {
        _searchDown = e.status == 503;
        _note = e.status == 503 || e.status == 429 ? e.message : null;
      });
      _showAnswer();
    } on FormatException {
      // An answer the app can't read: the box stays a plain one.
    }
  }

  /// The box being typed in stands just above the phone's keyboard, or at the
  /// foot of the page, so what comes under it was out of sight. The page
  /// scrolls up until it shows, and never further than the box itself.
  void _showAnswer() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_focused) return;
    final page = Scrollable.maybeOf(context)?.position;
    final field = context.findRenderObject();
    final view = RenderAbstractViewport.maybeOf(field);
    if (page == null || field == null || view == null) return;
    final to = min(
      view.getOffsetToReveal(field, 1).offset,
      view.getOffsetToReveal(field, 0).offset,
    ).clamp(page.minScrollExtent, page.maxScrollExtent);
    if (to <= page.pixels) return;
    if (MediaQuery.disableAnimationsOf(context)) return page.jumpTo(to);
    page.animateTo(
      to,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  });

  Future<void> _loadRecent() async {
    if (_recentAsked || !widget.withRecent) return;
    _recentAsked = true;
    try {
      final json = await ref.read(apiClientProvider).get('/api/v1/places');
      final found = PlaceSearch.fromJson(json);
      if (!mounted) return;
      setState(() {
        _recent = found.recent;
        _credit = found.credit;
      });
      _showAnswer();
    } on ApiError {
      // No list of last places: the coach types instead.
    } on FormatException {
      // The same.
    }
  }

  Future<void> _pick(PlaceSuggestion suggestion) async {
    if (_picking) return; // Enter twice, before the row turns off
    _timer?.cancel();
    setState(() {
      _picking = true;
      _note = null;
    });
    try {
      if (widget.onPick case final onPick?) {
        _place.pick(
          placeId: await onPick(suggestion, _session),
          name: suggestion.name,
          address: suggestion.address,
        );
      } else {
        final json = await ref
            .read(apiClientProvider)
            .post(
              '/api/v1/places',
              body: {
                'google_place_id': suggestion.googlePlaceId,
                'session': _session,
              },
              asks: true,
            );
        final saved = jsonMap(json, 'place');
        _place.pick(
          placeId: jsonString(saved, 'id'),
          name: suggestion.name,
          address: jsonOptString(saved, 'address') ?? suggestion.address,
        );
      }
      if (!mounted) return;
      setState(() {
        _suggestions = const [];
        _session = newPlaceSession();
      });
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _searchDown = e.status == 503;
          _note = e.message;
        });
      }
    } on FormatException {
      if (mounted) {
        setState(() {
          _searchDown = false;
          _note = unreadableAnswer;
        });
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _pickRecent(RecentPlace recent) {
    _timer?.cancel();
    _place.pick(
      placeId: recent.placeId,
      name: recent.name,
      address: recent.address,
    );
    setState(() => _suggestions = const []);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final typed = _place.name;
    final picked = _place.placeId != null;
    final showRecent =
        widget.withRecent && _focused && typed.isEmpty && _recent.isNotEmpty;
    // One tap region with the text boxes, so that on a computer a click on a
    // suggestion doesn't first take the cursor out of the box and close the
    // list under the pointer.
    return TextFieldTapRegion(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          // The list is part of the box: Tab goes from the box into it, and it
          // stays while a place in it has the focus. Out of the screen reader's
          // tree: with the list inside, it made the box a new one there at the
          // first letter, and a browser then lost what was typed.
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            includeSemantics: false,
            onFocusChange: (focused) {
              setState(() => _focused = focused);
              if (focused) _loadRecent();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space8,
              children: [
                HcTextField(
                  label: widget.label,
                  controller: _place.text,
                  enabled: widget.enabled,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: _typed,
                ),
                if (picked)
                  _Picked(address: _place.address)
                else if (_suggestions.isNotEmpty)
                  _Choices(
                    heading: 'Pick the place',
                    credit: _credit,
                    busy: _picking,
                    rows: [
                      for (final (i, s) in _suggestions.indexed)
                        _ChoiceRow(
                          key: Key('place-suggestion-$i'),
                          icon: Symbols.location_on_rounded,
                          name: s.name,
                          address: s.address,
                          onTap: _picking ? null : () => _pick(s),
                        ),
                    ],
                  )
                else if (showRecent)
                  _Choices(
                    heading: 'Your last places',
                    credit: null,
                    busy: false,
                    rows: [
                      for (final (i, r) in _recent.indexed)
                        _ChoiceRow(
                          key: Key('place-recent-$i'),
                          icon: Symbols.history_rounded,
                          name: r.name,
                          address: r.address,
                          onTap: () => _pickRecent(r),
                        ),
                    ],
                  )
                else if (_nothingFor != null && _nothingFor == typed)
                  Text(
                    'No place found for that. Check the spelling, or try the postal '
                    'code.',
                    style: HiCoachText.caption.copyWith(color: c.grey),
                  ),
                if (_note != null)
                  Text(
                    _note!,
                    style: HiCoachText.caption.copyWith(
                      color: _searchDown ? c.ink2 : c.danger,
                    ),
                  ),
              ],
            ),
          ),
          if (widget.withDetail)
            HcTextField(
              label: 'Court or meeting point (optional)',
              controller: _place.detail,
              enabled: widget.enabled,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
            ),
        ],
      ),
    );
  }
}

/// Under the box once a place is picked: a tick and its address, so the coach
/// sees the words are a real place and not only typed.
class _Picked extends StatelessWidget {
  const _Picked({required this.address});

  final String? address;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      key: const Key('place-picked'),
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Icon(Symbols.check_circle_rounded, size: 16, color: c.emerald700),
        Expanded(
          child: Text(
            address ?? 'Picked from Google Maps',
            style: HiCoachText.caption.copyWith(color: c.ink2),
          ),
        ),
      ],
    );
  }
}

/// A short list to pick from, under the place box.
class _Choices extends StatelessWidget {
  const _Choices({
    required this.heading,
    required this.credit,
    required this.busy,
    required this.rows,
  });

  final String heading;

  /// "Google Maps", which Google asks to see under its suggestions.
  final String? credit;
  final bool busy;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(
          busy ? 'Saving the place…' : heading,
          style: HiCoachText.caption.copyWith(
            color: c.grey,
            fontWeight: FontWeight.w600,
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: c.paper,
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: c.line),
                row,
              ],
            ],
          ),
        ),
        if (credit != null)
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              credit!,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          ),
      ],
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    super.key,
    required this.icon,
    required this.name,
    required this.address,
    required this.onTap,
  });

  final IconData icon;
  final String name;
  final String? address;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcTapSemantics(
      button: true,
      enabled: onTap != null,
      label: address == null ? name : '$name, $address',
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 52),
          color: pressed ? c.emerald50 : null,
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space12,
            vertical: HiCoachShape.space8,
          ),
          child: Row(
            spacing: HiCoachShape.space12,
            children: [
              Icon(icon, size: 20, color: c.grey),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      name,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    if (address != null)
                      Text(
                        address!,
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
