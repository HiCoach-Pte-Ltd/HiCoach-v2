import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import 'package_models.dart';
import 'student_lesson_screen.dart' show StudentFact, StudentPageBand;
import 'student_package_link_screen.dart' show PackageCoachRow, PackageDealBox;
import 'student_page.dart';
import 'student_providers.dart';

/// Coach [slug]'s packages on offer (Joshua, 21 Dec 2026: "make it easy for
/// people who want to buy a package"; hicoach.app/daniel-reyes/packages),
/// from "Buy a package" on their booking screen. Only the way in: a package
/// picked opens the package link's screen, where it is read in full and
/// bought. Every word and amount is the API's.
class StudentCoachPackagesScreen extends ConsumerStatefulWidget {
  const StudentCoachPackagesScreen({super.key, required this.slug});

  final String slug;

  @override
  ConsumerState<StudentCoachPackagesScreen> createState() =>
      _StudentCoachPackagesScreenState();
}

class _StudentCoachPackagesScreenState
    extends ConsumerState<StudentCoachPackagesScreen> {
  /// The package being picked: every button is off until it answers, so a
  /// double tap opens one screen.
  String? _picking;

  /// Why the last pick was refused, in the API's words.
  String? _refusal;

  /// Asks for the link this login buys [offer] through and opens its screen.
  /// Nothing is bought here.
  Future<void> _pick(PackageOffer offer) async {
    if (_picking != null) return;
    setState(() {
      _picking = offer.id;
      _refusal = null;
    });
    final router = GoRouter.of(context);
    try {
      final code = jsonString(
        await ref.read(apiClientProvider).post(offer.apiPath),
        'code',
      );
      // Left meanwhile: no package over the page they are on now.
      if (!stillOpen(this)) return;
      setState(() => _picking = null);
      await router.push(Routes.studentPackageLink(code));
    } on Object catch (e) {
      // A 401 is a sign-out the session is already acting on.
      if (!mounted || (e is ApiError && e.status == 401)) return;
      // Paused meanwhile, or the login was stopped: the list says how it
      // stands now.
      if (e is ApiError) ref.invalidate(coachPackagesProvider(widget.slug));
      setState(() {
        _picking = null;
        _refusal = refusalMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final provider = coachPackagesProvider(widget.slug);
    final state = ref.watch(provider);
    final page = state.value;
    final back = Routes.studentBook(widget.slug);
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(provider.future);
      },
      band: StudentPageBand(when: page?.title ?? 'Buy a package', back: back),
      children: page == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load the packages.",
                onRetry: () => ref.invalidate(provider),
              ),
            ]
          : [
              if (_refusal case final refusal?) StudentRefusal(refusal),
              PackageCoachRow(
                name: page.coachName,
                photoUrl: page.coachPhotoUrl,
              ),
              Text(
                page.line,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
              for (final offer in page.offers)
                _Offer(
                  offer: offer,
                  only: page.offers.length == 1,
                  picking: _picking == offer.id,
                  onPick: _picking == null ? () => _pick(offer) : null,
                ),
              if (page.help case final help?)
                FilledButton(
                  // Not openPage: it would read the number in the address as
                  // a coach's page.
                  onPressed: () => openFix(
                    GoRouter.of(context),
                    ref.read(sharingProvider),
                    help.url,
                  ),
                  child: Text(help.label, textAlign: TextAlign.center),
                ),
              if (page.bookButton case final label?)
                FilledButton(
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go(back),
                  child: Text(label, textAlign: TextAlign.center),
                ),
            ],
    );
  }
}

/// One package, as hicoach.app's list has it: its name as a heading, the deal
/// or the price, the last day of its credit, and its button. Space above sets
/// it apart from the one before.
class _Offer extends StatelessWidget {
  const _Offer({
    required this.offer,
    required this.only,
    required this.picking,
    required this.onPick,
  });

  final PackageOffer offer;

  /// The only package has the page's main button; of several, none is.
  final bool only;
  final bool picking;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final label = picking
        ? StudentSending(label: offer.button)
        : Text(
            offer.button,
            // Every button says the same, so it is heard with its package.
            semanticsLabel: '${offer.button}: ${offer.title}',
            textAlign: TextAlign.center,
          );
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: [
          Semantics(
            header: true,
            child: Text(
              offer.title,
              style: HiCoachText.title2.copyWith(color: context.colors.ink),
            ),
          ),
          if (offer.deal case final deal?) PackageDealBox(deal),
          if (offer.rows.isNotEmpty)
            HcList(children: [for (final row in offer.rows) StudentFact(row)]),
          only
              ? FilledButton(onPressed: onPick, child: label)
              : OutlinedButton(onPressed: onPick, child: label),
        ],
      ),
    );
  }
}
