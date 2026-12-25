import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/services.dart' show TextInputFormatter;
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/refusal.dart' show bringIntoView;
import '../../core/widgets/segmented_control.dart';
import '../links/link_form_widgets.dart' show LinkDropdown;
import '../places/place_field.dart';
import '../places/place_models.dart';
import 'booking_models.dart';
import 'student_page.dart';

/// The rows of the details step (design/student, Book-details); the promo
/// code's only while the coach has a code running.
enum BookingRow { place, court, note, promo }

/// Where a refusal is said: on the times, on the custom time, under the
/// place, under the new child, or above the button. One about the promo code
/// is above the button too, until the code is typed over.
enum BookingAt { times, custom, place, child, send, promo }

/// What the details step holds. Everything sent is made from it, so a
/// request sent again after a dropped connection is the same request.
class BookingForm {
  BookingForm({required VoidCallback onPlaceChanged}) {
    // Other words typed over a picked place leave it only typed: its
    // ticket and charge go, and the money line is read again.
    place.addListener(() {
      if (picked != null && place.placeId != picked!.ticket) {
        picked = null;
        onPlaceChanged();
      }
    });
  }

  /// Sent as `sport_id`; the first is picked, as on hicoach.app.
  String? sport;
  String classSize = '';

  /// A group class is picked and its place isn't set yet: the server refuses
  /// it so, whatever else is asked for.
  bool get needsPlace => classSize.isNotEmpty && place.name.isEmpty;
  String who = '';
  final childName = TextEditingController();
  int? childYear;

  /// A new child's name or birth year isn't there yet: refused the same way.
  bool get needsChild =>
      who == BookingScreen.newChildId &&
      (childName.text.trim().isEmpty || childYear == null);
  bool repeat = false;
  final place = PlaceFieldController();

  /// The place picked from the suggestions, with its charge.
  PickedPlace? picked;
  String court = '';
  final title = TextEditingController();
  final note = TextEditingController();

  /// The promo code as typed; the server reads it and says what it does.
  final promo = TextEditingController();
  String get _promoCode => promo.text.trim();

  /// Whether anything was typed, on whichever step it was.
  bool get typed => [
    childName,
    title,
    note,
    promo,
    place.text,
    place.detail,
  ].any((box) => box.text.trim().isNotEmpty);

  /// The row open now.
  BookingRow? open;

  bool _started = false;

  /// The first time the details step opens: the first of each choice.
  void startFor(BookingScreen screen) {
    if (_started) return;
    _started = true;
    sport = screen.sports.firstOrNull?.value;
    classSize = screen.classChoices.firstOrNull?.value ?? '';
    who = screen.people.firstOrNull?.value ?? '';
    court = screen.courtChoices.firstOrNull?.value ?? '';
  }

  /// What the money line and the heading depend on. A custom time is never
  /// [weekly], so it sends no `repeat`.
  Map<String, Object> detailsQuery({bool weekly = true}) => {
    'sport_id': ?sport,
    if (weekly && repeat) 'repeat': 'true',
    if (classSize.isNotEmpty) 'class_size': classSize,
    if (picked case final p?) ...{
      'place_ticket': p.ticket,
      'place_charge_cents': '${p.chargeCents}',
    },
    if (_promoCode.isNotEmpty) 'promo_code': _promoCode,
    if (who.isNotEmpty) 'learner_id': who,
  };

  /// Everything but the times and the length, or the custom time, which is
  /// never [weekly].
  Map<String, Object> body({bool weekly = true}) {
    final childName = this.childName.text.trim();
    final title = this.title.text.trim();
    final note = this.note.text.trim();
    return {
      'sport_id': ?sport,
      if (weekly) 'repeat': repeat,
      'learner_id': who,
      if (who == BookingScreen.newChildId) ...{
        'child_name': childName,
        'child_birth_year': ?childYear,
      },
      if (place.name.isNotEmpty) 'location_name': place.name,
      if (picked case final p?) ...{
        'place_ticket': p.ticket,
        'place_charge_cents': p.chargeCents,
        'place_session': p.session,
      },
      if (place.detailText.isNotEmpty) 'location_detail': place.detailText,
      if (classSize.isNotEmpty) 'class_size': classSize,
      if (court.isNotEmpty) 'court_booker': court,
      if (title.isNotEmpty) 'title': title,
      if (note.isNotEmpty) 'note': note,
      if (_promoCode.isNotEmpty) 'promo_code': _promoCode,
    };
  }

  void dispose() {
    childName.dispose();
    place.dispose();
    title.dispose();
    note.dispose();
    promo.dispose();
  }
}

/// Who it is for, every week or not, and the rows: Place, Court booking,
/// Note and, while the coach has a code running, Promo code, each saying
/// what is set and opening when tapped. The sport and the class size come
/// first when the coach offers a choice.
class BookingDetailsStep extends StatelessWidget {
  const BookingDetailsStep({
    super.key,
    required this.screen,
    required this.form,
    required this.enabled,
    required this.refusal,
    required this.onPickPlace,
    required this.onChanged,
    required this.onRequestChanged,
    required this.onPromoTyped,
    this.promoRefusal,
    this.weekly = true,
  });

  final BookingScreen screen;
  final BookingForm form;

  /// False for a custom time: one lesson, so no "Repeat every week".
  final bool weekly;
  final bool enabled;
  final ({String message, BookingAt at})? refusal;
  final Future<String> Function(PlaceSuggestion, String session) onPickPlace;

  /// Something changed that only the form shows.
  final VoidCallback onChanged;

  /// Something changed that the money line depends on.
  final VoidCallback onRequestChanged;

  /// The promo code changed: the money line is asked for again once the
  /// typing stops.
  final VoidCallback onPromoTyped;

  /// Why the code typed can't be used ([BookingDetails.promoRefusal]).
  final String? promoRefusal;

  String? _refusalAt(BookingAt at) =>
      refusal?.at == at ? refusal!.message : null;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space20,
      children: [
        if (screen.sports.isNotEmpty)
          _Choice(
            label: 'Sport',
            choices: screen.sports,
            value: form.sport,
            onChanged: enabled
                ? (v) {
                    form.sport = v;
                    onRequestChanged();
                  }
                : null,
          ),
        if (screen.classChoices.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              _Choice(
                label: screen.classLabel ?? '',
                choices: screen.classChoices,
                value: form.classSize,
                onChanged: enabled
                    ? (v) {
                        form.classSize = v;
                        // A class needs a place, so its row opens.
                        if (form.needsPlace) form.open = BookingRow.place;
                        onRequestChanged();
                      }
                    : null,
              ),
              for (final line in screen.classLines)
                Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
            ],
          ),
        _Choice(
          label: screen.whoLabel,
          choices: screen.people,
          value: form.who,
          onChanged: enabled
              ? (v) {
                  form.who = v;
                  onRequestChanged();
                }
              : null,
        ),
        if (form.who == BookingScreen.newChildId) ..._newChild(),
        if (weekly)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: form.repeat,
            onChanged: enabled
                ? (on) {
                    form.repeat = on;
                    onRequestChanged();
                  }
                : null,
            title: Text(
              screen.repeatLabel,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
          ),
        _rows(context),
      ],
    );
  }

  List<Widget> _newChild() => [
    HcTextField(
      label: screen.newChild.nameLabel,
      controller: form.childName,
      enabled: enabled,
      maxLength: screen.newChild.nameMax,
      textCapitalization: TextCapitalization.words,
    ),
    LinkDropdown<int?>(
      label: screen.newChild.yearLabel,
      value: form.childYear,
      items: {
        null: 'Choose a year',
        for (final year in screen.newChild.years) year: '$year',
      },
      onChanged: (year) {
        form.childYear = year;
        onChanged();
      },
    ),
    if (_refusalAt(BookingAt.child) case final message?)
      StudentRefusal(message),
  ];

  Widget _rows(BuildContext context) {
    final c = context.colors;
    void toggle(BookingRow row) {
      form.open = form.open == row ? null : row;
      onChanged();
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        form.place,
        form.place.text,
        form.title,
        form.note,
        form.promo,
      ]),
      builder: (context, _) {
        final place = form.place.name;
        final court = screen.courtChoices
            .where((choice) => choice.value == form.court)
            .firstOrNull;
        final note = [
          form.title.text.trim(),
          form.note.text.trim(),
        ].where((words) => words.isNotEmpty).join(', ');
        final promo = form._promoCode;
        final rows = [
          (
            row: BookingRow.place,
            name: screen.placeRow,
            value: place.isNotEmpty
                ? place
                : form.classSize.isNotEmpty
                ? screen.place.needed
                : screen.place.unset,
            set: place.isNotEmpty,
            body: _placeBody,
          ),
          (
            row: BookingRow.court,
            name: screen.courtRow,
            value: court?.label ?? screen.courtUnset,
            set: form.court.isNotEmpty,
            body: _courtBody,
          ),
          (
            row: BookingRow.note,
            name: screen.noteRow,
            value: note.isNotEmpty ? note : screen.noteUnset,
            set: note.isNotEmpty,
            body: _noteBody,
          ),
          if (screen.promo case final row?)
            (
              row: BookingRow.promo,
              name: row.row,
              value: promo.isNotEmpty ? promo : row.unset,
              set: promo.isNotEmpty,
              body: (context) => _promoBody(context, row),
            ),
        ];
        return Container(
          decoration: BoxDecoration(
            color: c.paper,
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, r) in rows.indexed) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: c.line),
                BookingRowHead(
                  key: Key('booking-row-${r.row.name}'),
                  name: r.name,
                  value: r.value,
                  set: r.set,
                  open: form.open == r.row,
                  onTap: () => toggle(r.row),
                ),
                if (form.open == r.row)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      HiCoachShape.space16,
                      0,
                      HiCoachShape.space16,
                      HiCoachShape.space16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: HiCoachShape.space8,
                      children: r.body(context),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  List<Widget> _placeBody(BuildContext context) {
    final c = context.colors;
    final p = screen.place;
    final hint = HiCoachText.label.copyWith(color: c.grey);
    final placeHint = form.classSize.isEmpty ? p.hint : p.classHint;
    return [
      if (p.search) ...[
        HcPlaceField(
          controller: form.place,
          label: p.label,
          withRecent: false,
          onPick: onPickPlace,
        ),
        if (placeHint != null) Text(placeHint, style: hint),
        if (form.picked?.chargeLine case final charge?)
          Text(charge, style: HiCoachText.labelStrong.copyWith(color: c.ink))
        else if (p.chargeHint case final charge?)
          Text(charge, style: hint),
      ] else ...[
        HcTextField(
          label: p.label,
          controller: form.place.text,
          enabled: enabled,
          maxLength: p.max,
          textCapitalization: TextCapitalization.sentences,
        ),
        if (placeHint != null) Text(placeHint, style: hint),
        HcTextField(
          label: p.detailLabel,
          controller: form.place.detail,
          enabled: enabled,
          maxLength: p.detailMax,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
      if (_refusalAt(BookingAt.place) case final message?)
        StudentRefusal(message),
    ];
  }

  List<Widget> _courtBody(BuildContext context) => [
    Text(
      screen.courtQuestion,
      style: HiCoachText.label.copyWith(color: context.colors.ink),
    ),
    HcRadioList(
      children: [
        for (final choice in screen.courtChoices)
          HcRadioRow(
            label: choice.label,
            selected: form.court == choice.value,
            onTap: enabled
                ? () {
                    form.court = choice.value;
                    onChanged();
                  }
                : null,
          ),
      ],
    ),
  ];

  List<Widget> _noteBody(BuildContext context) => [
    if (screen.title case final title?) ...[
      HcTextField(
        label: title.label,
        controller: form.title,
        enabled: enabled,
        maxLength: title.max,
        textCapitalization: TextCapitalization.sentences,
      ),
      Text(
        title.hint,
        style: HiCoachText.label.copyWith(color: context.colors.grey),
      ),
    ],
    HcTextField(
      label: screen.noteLabel,
      controller: form.note,
      enabled: enabled,
      maxLength: screen.noteMax,
      maxLines: 4,
      keyboardType: TextInputType.multiline,
      textCapitalization: TextCapitalization.sentences,
    ),
  ];

  List<Widget> _promoBody(BuildContext context, PromoRow row) => [
    PromoCodeField(
      row: row,
      controller: form.promo,
      enabled: enabled,
      onTyped: onPromoTyped,
      refusal: _refusalAt(BookingAt.promo) ?? promoRefusal,
    ),
  ];
}

/// The promo code's box, in capitals as typed, with the row's hint under it;
/// a lesson's and a package's. [refusal] is why the code typed can't be used,
/// said under the box, brought into view over the keyboard and read out.
class PromoCodeField extends StatefulWidget {
  const PromoCodeField({
    super.key,
    required this.row,
    required this.controller,
    required this.enabled,
    required this.onTyped,
    this.refusal,
  });

  final PromoRow row;
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onTyped;
  final String? refusal;

  @override
  State<PromoCodeField> createState() => _PromoCodeFieldState();
}

class _PromoCodeFieldState extends State<PromoCodeField> {
  final _box = GlobalKey();

  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(PromoCodeField old) {
    super.didUpdateWidget(old);
    if (old.refusal != widget.refusal) _show();
  }

  void _show() {
    final refusal = widget.refusal;
    if (refusal == null) return;
    bringIntoView(() => _box.currentContext);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Where announcing doesn't work (Android), the box's error is a live
      // region of its own; on an iPhone nothing would read it out.
      if (!mounted || !MediaQuery.supportsAnnounceOf(context)) return;
      SemanticsService.sendAnnouncement(
        View.of(context),
        refusal,
        TextDirection.ltr,
      );
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: HiCoachShape.space8,
    children: [
      HcTextField(
        key: _box,
        label: widget.row.label,
        controller: widget.controller,
        enabled: widget.enabled,
        errorText: widget.refusal,
        maxLength: widget.row.max,
        textCapitalization: TextCapitalization.characters,
        // Capitals as typed: the code is kept that way.
        inputFormatters: [
          TextInputFormatter.withFunction(
            (_, typed) => typed.copyWith(text: typed.text.toUpperCase()),
          ),
        ],
        onChanged: (_) => widget.onTyped(),
      ),
      Text(
        widget.row.hint,
        style: HiCoachText.label.copyWith(color: context.colors.grey),
      ),
    ],
  );
}

/// One answer from a few: segments for two to four, a list for more.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.choices,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<BookingChoice> choices;
  final String? value;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final onChanged = this.onChanged;
    final picked = choices.indexWhere((choice) => choice.value == value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        // It names the choice below it, so it isn't read twice.
        ExcludeSemantics(
          child: Text(label, style: HiCoachText.label.copyWith(color: c.ink)),
        ),
        if (choices.length >= 2 && choices.length <= 4)
          Semantics(
            label: label,
            container: true,
            child: HcSegmentedControl(
              segments: [
                for (final choice in choices)
                  HcSegment(choice.label, enabled: onChanged != null),
              ],
              selectedIndex: picked < 0 ? 0 : picked,
              onChanged: (i) => onChanged?.call(choices[i].value),
            ),
          )
        else
          HcRadioList(
            label: label,
            children: [
              for (final choice in choices)
                HcRadioRow(
                  label: choice.label,
                  selected: choice.value == value,
                  onTap: onChanged == null
                      ? null
                      : () => onChanged(choice.value),
                ),
            ],
          ),
      ],
    );
  }
}

/// A row's name, what is set, and a chevron; tapped, it opens or closes.
/// The custom time's Day, Starts and Ends are rows like these too.
class BookingRowHead extends StatelessWidget {
  const BookingRowHead({
    super.key,
    required this.name,
    required this.value,
    required this.set,
    required this.open,
    required this.onTap,
  });

  final String name;
  final String value;
  final bool set;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final title = Text(
      name,
      style: HiCoachText.labelStrong.copyWith(color: c.ink),
    );
    final valueStyle = HiCoachText.label.copyWith(color: set ? c.ink : c.grey);
    return HcTapSemantics(
      button: true,
      expanded: open,
      label: '$name, $value',
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 52),
          color: pressed ? c.emerald50 : null,
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space16,
            HiCoachShape.space8,
            HiCoachShape.space12,
            HiCoachShape.space8,
          ),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              spacing: HiCoachShape.space8,
              children: [
                // Beside its name, large text would cut the value off.
                if (HcLayout.largeTextOf(context))
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        Text(value, style: valueStyle),
                      ],
                    ),
                  )
                else ...[
                  // A long name wraps rather than pushing the row off.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                    child: title,
                  ),
                  Expanded(
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: valueStyle,
                    ),
                  ),
                ],
                Icon(
                  open
                      ? Symbols.expand_less_rounded
                      : Symbols.chevron_right_rounded,
                  size: 20,
                  color: c.grey,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
