import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'group_class_models.dart';

/// One group class of the coach, as its screen shows it. Dropped when the
/// screen is left, so every visit starts from the API. Reload with
/// `ref.invalidate(groupClassProvider(id))`.
final groupClassProvider = AsyncNotifierProvider.autoDispose
    .family<GroupClassController, GroupClassDetails, String>(
      GroupClassController.new,
    );

class GroupClassController extends AsyncNotifier<GroupClassDetails> {
  GroupClassController(this.id);

  final String id;

  @override
  Future<GroupClassDetails> build() async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/group_classes/$id');
    return GroupClassDetails.fromJson(json);
  }
}
