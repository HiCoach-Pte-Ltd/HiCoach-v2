import 'package:flutter/services.dart' show appBuildName;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/sharing/sharing.dart';
import '../core/widgets/hicoach_logo.dart';
import '../core/widgets/phone_frame.dart';
import '../core/widgets/typed_text.dart';
import '../features/chat/chat_parts.dart' show ChatComposer;
import '../features/student_side/follows_others.dart';
import 'app_line.dart';
import 'install_referrer.dart' show isAndroidProvider;
import 'providers.dart';
import 'theme/hicoach_colors.dart';
import 'theme/hicoach_text.dart';
import 'theme/hicoach_theme.dart';

/// This app's version name ("2.0.0"), as the build set it. Null when the
/// build set none: then there is nothing to ask the server about. Tests set
/// it.
final appVersionNameProvider = Provider<String?>((_) => appBuildName);

/// What the server says when this app is too old to use
/// (`GET /api/v1/app_version`, docs/api/README.md): the words of the
/// "Update required" screen and the store link its button opens.
class UpdateRequired {
  const UpdateRequired({
    required this.title,
    required this.line,
    required this.buttonLabel,
    required this.storeUrl,
  });

  final String title;
  final String line;
  final String buttonLabel;
  final Uri storeUrl;
}

/// Whether this app must be updated before it can be used; null while it
/// need not be. The server decides (docs/requirements.md, "The app",
/// "Update required"): the app sends its platform and version name and
/// compares nothing itself.
final updateRequiredProvider = NotifierProvider<UpdateCheck, UpdateRequired?>(
  UpdateCheck.new,
);

class UpdateCheck extends Notifier<UpdateRequired?> {
  @override
  UpdateRequired? build() => null;

  /// Asks the server. A request that fails, or an answer the app can't
  /// read, changes nothing: the app goes on as it was. The browser build
  /// never asks, because a browser always loads the newest app. While
  /// [midway] says the person is in the middle of something, a yes is left for
  /// the next time the app comes back or starts.
  Future<void> check({bool Function()? midway}) async {
    final version = ref.read(appVersionNameProvider);
    if (ref.read(isWebProvider) || version == null) return;
    try {
      final answer = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/app_version',
            query: {
              'platform': ref.read(isAndroidProvider) ? 'android' : 'ios',
              'version': version,
            },
          );
      if (!ref.mounted) return;
      ref.read(appLineProvider.notifier).fromStaff(answer['notice']);
      if (answer['update_required'] == false) {
        state = null;
        return;
      }
      final title = answer['title'];
      final line = answer['line'];
      final label = answer['button_label'];
      final link = answer['store_url'];
      final url = link is String ? Uri.tryParse(link) : null;
      if (answer['update_required'] == true &&
          title is String &&
          line is String &&
          label is String &&
          url != null &&
          url.hasScheme &&
          !(state == null && (midway?.call() ?? false))) {
        state = UpdateRequired(
          title: title,
          line: line,
          buttonLabel: label,
          storeUrl: url,
        );
      }
    } on Object {
      // No signal, or the server is down: never a reason to stop the app.
    }
  }
}

/// Asks whether this app must be updated when the app starts and each time
/// it comes back to the front. While the server says so, the "Update
/// required" screen takes the place of the whole app, signed in or not, and
/// nothing closes it.
class UpdateRequiredGate extends ConsumerStatefulWidget {
  const UpdateRequiredGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<UpdateRequiredGate> createState() => _UpdateRequiredGateState();
}

class _UpdateRequiredGateState extends ConsumerState<UpdateRequiredGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(updateRequiredProvider.notifier).check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(appLineProvider.notifier).forgetRefusal();
      ref.read(updateRequiredProvider.notifier).check(midway: _midway);
    }
  }

  /// Whether something typed isn't sent, or a payment or a booking is on its
  /// way (the bank's own app was open over this one): "Update HiCoach" would
  /// take it away.
  bool _midway() {
    if (!mounted) return false;
    var found = TypedText.anywhere;
    void look(Element e) {
      if (found) return;
      final widget = e.widget;
      found =
          widget is ChatComposer && widget.controller.text.trim().isNotEmpty ||
          e is StatefulElement &&
              e.state is FollowsOthers &&
              (e.state as FollowsOthers).halfDone;
      e.visitChildren(look);
    }

    context.visitChildElements(look);
    return found;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final update = ref.watch(updateRequiredProvider);
    // The app itself isn't built under the screen: an app too old to use
    // stops asking the server for anything else.
    return update == null
        ? AppLineFrame(child: widget.child)
        : PhoneFrame(child: UpdateRequiredScreen(update: update));
  }
}

/// "Update HiCoach": the server's title and line, and one button that opens
/// the App Store or Google Play at HiCoach. Laid out as the questions after
/// sign-in are (YourNameScreen).
class UpdateRequiredScreen extends ConsumerStatefulWidget {
  const UpdateRequiredScreen({super.key, required this.update});

  final UpdateRequired update;

  @override
  ConsumerState<UpdateRequiredScreen> createState() =>
      _UpdateRequiredScreenState();
}

class _UpdateRequiredScreenState extends ConsumerState<UpdateRequiredScreen> {
  /// The store didn't open (a phone without it).
  bool _notOpened = false;

  Future<void> _open() async {
    var opened = false;
    try {
      opened = await ref.read(sharingProvider).open(widget.update.storeUrl);
    } on Object {
      // Nothing on the phone opens the link.
    }
    if (mounted) setState(() => _notOpened = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final update = widget.update;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        // Fills the screen, and scrolls when large text needs more.
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(HiCoachShape.margin),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: box.maxHeight - 2 * HiCoachShape.margin,
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: HiCoachShape.space8),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: HiCoachLockup(),
                    ),
                    const SizedBox(height: HiCoachShape.space32),
                    Semantics(
                      header: true,
                      child: Text(
                        update.title,
                        style: HiCoachText.title1.copyWith(color: c.ink),
                      ),
                    ),
                    const SizedBox(height: HiCoachShape.space8),
                    Text(
                      update.line,
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    ),
                    const SizedBox(height: HiCoachShape.space24),
                    const Spacer(),
                    if (_notOpened) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          "Couldn't open the store. Search for HiCoach in "
                          "your phone's app store.",
                          style: HiCoachText.label.copyWith(
                            color: c.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: HiCoachShape.space12),
                    ],
                    FilledButton(
                      onPressed: _open,
                      child: Text(
                        update.buttonLabel,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: HiCoachShape.space16),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
