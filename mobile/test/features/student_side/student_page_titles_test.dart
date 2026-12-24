import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import '../../support/fake_api.dart';
import '../../support/student_screens.dart';

/// A page that is always called the same says its name while it couldn't be
/// read, not only a dark top with Back; and it is the name the API gives it.
void main() {
  for (final (title, route) in [
    ('Find a coach', Routes.studentFind),
    ('Buy a package', Routes.studentCoachPackages('daniel-reyes')),
    ('Reviews', Routes.studentReviews('daniel-reyes')),
    ('Your card', Routes.studentCard),
    ('Your packages', Routes.studentPackages),
    ('Payments', Routes.studentPayments),
    ('Your children', Routes.studentChildren),
    ('Holidays', Routes.studentHolidays),
    ('Google Calendar', Routes.studentCalendar),
  ]) {
    testWidgets('"$title" keeps its title when it cannot be read', (t) async {
      final h = t.ensureSemantics();
      var down = true;
      final app = studentAppWith(
        (o) => down && o.path.startsWith('/api/v1/student/')
            ? errorReply(500, 'server_error')
            : null,
      );
      await app.pump(t);
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      SemanticsFinder named() => find.semantics.byPredicate(
        (n) => n.flagsCollection.isHeader && n.label == title,
      );
      expect(named(), findsOne);

      down = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Try again'), findsNothing);
      expect(named(), findsOne);
      h.dispose();
    });
  }
}
