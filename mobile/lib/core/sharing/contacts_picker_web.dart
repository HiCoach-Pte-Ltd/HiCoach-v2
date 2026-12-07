import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'sharing.dart';

/// The browser's Contact Picker (`navigator.contacts.select`), which only
/// some browsers have (Chrome on Android).
ContactsPicker createContactsPicker() => WebContactsPicker();

class WebContactsPicker implements ContactsPicker {
  JSObject? get _contacts {
    final navigator = globalContext.getProperty<JSObject?>('navigator'.toJS);
    return navigator?.getProperty<JSObject?>('contacts'.toJS);
  }

  @override
  bool get available => _contacts != null;

  @override
  Future<List<PickedContact>> pick() async {
    final contacts = _contacts;
    if (contacts == null) return const [];
    final options = JSObject()..setProperty('multiple'.toJS, true.toJS);
    try {
      final chosen = await contacts
          .callMethod<JSPromise<JSArray<JSObject>>>(
            'select'.toJS,
            <JSString>['name'.toJS, 'tel'.toJS].toJS,
            options,
          )
          .toDart;
      return [
        for (final c in chosen.toDart)
          if (_first(c, 'name') case final name?)
            if (_first(c, 'tel') case final tel?)
              PickedContact(name: name, mobile: tel),
      ];
    } catch (_) {
      // Closed, or not allowed: nothing picked.
      return const [];
    }
  }

  static String? _first(JSObject contact, String key) {
    final list = contact.getProperty<JSArray<JSString>?>(key.toJS);
    final first = list?.toDart.firstOrNull?.toDart.trim();
    return first == null || first.isEmpty ? null : first;
  }
}
