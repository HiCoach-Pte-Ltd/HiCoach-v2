import 'sharing.dart';

/// Outside the browser the app can't read contacts (no permission is asked).
ContactsPicker createContactsPicker() => const NoContactsPicker();

class NoContactsPicker implements ContactsPicker {
  const NoContactsPicker();

  @override
  bool get available => false;

  @override
  Future<List<PickedContact>> pick() async => const [];
}
