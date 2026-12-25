import EventKit
import Flutter
import SafariServices
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let phoneCalendar = PhoneCalendarChannel()
  private var webPages: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // The old app had this id too, so an update can leave its number on the icon and its reminders still to
    // come. HiCoach makes neither now, so nothing else would ever take them away.
    // Taking the number away also clears the notices already in the iPhone's list.
    UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    if application.applicationIconBadgeNumber > 0 { application.applicationIconBadgeNumber = 0 }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    phoneCalendar.listen(on: engineBridge.applicationRegistrar.messenger())
    listenForWebPages(on: engineBridge.applicationRegistrar.messenger())
  }

  /// forgetWebPages (lib/core/sharing/sharing.dart) signs hicoach.app's pages in Safari's view inside the app
  /// out, once a login has left the iPhone. iOS 15 has nothing for it: there they stay signed in. The channel
  /// has the name it has on Android (MainActivity.kt).
  private func listenForWebPages(on messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.app.hiCoach/alarm", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "forgetWebPages" else { return result(FlutterMethodNotImplemented) }
      if #available(iOS 16.0, *) {
        SFSafariViewController.DataStore.default.clearWebsiteData(completionHandler: nil)
      }
      result(nil)
    }
    webPages = channel
  }
}

/// Apple Calendar on the iPhone (slice 9), through EventKit, for
/// lib/core/calendar/phone_calendar.dart (IosPhoneCalendar). It only reads and
/// writes: which events belong in the HiCoach calendar is the server's to say.
/// Times cross the channel as milliseconds since 1970. The methods:
///   access                 "not_asked", "refused", "add_only" or "full"
///   ask                    iOS's question for full access, then access
///   calendars              [{id, title, default, hicoach}]
///   events                 {calendars, from, to}: the chosen calendars' events,
///                          [{calendar, starts_at, ends_at, all_day, free, busy,
///                          out_of_office, declined, cancelled}]; never a title, place or note
///   findHiCoachCalendar    {make}: whether there is a HiCoach calendar (made
///                          first, with make)
///   hicoachEvents          {from, to}: the events of the HiCoach calendar
///                          HiCoach writes into that have an address, [{url,
///                          title, location, notes, starts_at, ends_at}]
///   apply                  {make_calendar, put, remove, from, to}: with
///                          make_calendar, deletes every HiCoach calendar and
///                          makes a new one; writes each of put over the event
///                          with its url (in Singapore time), and removes the
///                          events whose url is in remove
///   holdsOwnEvents         whether a HiCoach calendar holds an event the
///                          person added, from two years back to two years
///                          ahead
///   removeHiCoachCalendar  {kept_only}: deletes every HiCoach calendar; with
///                          kept_only, never one found by its title, which
///                          can be another iPhone's in the same iCloud
/// Which calendars are HiCoach's: those whose identifier HiCoach kept in
/// UserDefaults when it made them, whatever they are called now (a renamed one
/// is still found, so it isn't made twice). Only when none of the kept ones is
/// on the iPhone (UserDefaults goes with a reinstall; a full iCloud sync can
/// change identifiers), a writable calendar titled "HiCoach" whose every event
/// carries a hicoach://event/ address (an empty one counts) is taken as
/// HiCoach's, and kept from then on. Nothing else is ever deleted or written.
/// HiCoach writes into the last kept one.
/// Everything that touches the store runs on one queue of its own, one call at
/// a time, and answers on the main thread.
final class PhoneCalendarChannel {
  private static let title = "HiCoach"
  private static let singapore = TimeZone(identifier: "Asia/Singapore")

  private let store = EKEventStore()
  private let queue = DispatchQueue(label: "com.app.hiCoach.calendar")
  private var channel: FlutterMethodChannel?

  func listen(on messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.app.hiCoach/calendar", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(FlutterMethodNotImplemented) }
      self.handle(call, result: result)
    }
    self.channel = channel
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    if call.method == "ask" { return ask(result) }
    queue.async {
      var answer: Any? = nil
      do {
        switch call.method {
        case "access":
          answer = self.access()
        case "calendars":
          answer = self.calendars()
        case "events":
          answer = self.events(
            ids: args["calendars"] as? [String] ?? [], from: Self.date(args["from"]), to: Self.date(args["to"]))
        case "findHiCoachCalendar":
          answer = try self.hicoachCalendar(make: args["make"] as? Bool ?? false) != nil
        case "hicoachEvents":
          answer = self.hicoachEvents(from: Self.date(args["from"]), to: Self.date(args["to"]))
        case "apply":
          try self.apply(args)
        case "holdsOwnEvents":
          answer = !self.hicoachCalendars().allSatisfy { self.onlyHiCoachEvents(in: $0) }
        case "removeHiCoachCalendar":
          try self.removeHiCoachCalendars(keptOnly: args["kept_only"] as? Bool ?? false)
        default:
          answer = FlutterMethodNotImplemented
        }
      } catch {
        // Nothing half-done stays in the store.
        self.store.reset()
        answer = FlutterError(code: "calendar", message: error.localizedDescription, details: nil)
      }
      DispatchQueue.main.async { result(answer) }
    }
  }

  // MARK: Permission

  private func access() -> String {
    let status = EKEventStore.authorizationStatus(for: .event)
    switch status {
    case .notDetermined: return "not_asked"
    case .restricted, .denied: return "refused"
    default: break
    }
    if #available(iOS 17.0, *) {
      if status == .writeOnly { return "add_only" }
      return status == .fullAccess ? "full" : "refused"
    }
    // Before iOS 17 the only other answer is .authorized, which is full access.
    return "full"
  }

  private func ask(_ result: @escaping FlutterResult) {
    let done: EKEventStoreRequestAccessCompletionHandler = { [weak self] _, _ in
      guard let self = self else { return }
      self.queue.async {
        // A store made before access was given sees the calendars after a reset.
        self.store.reset()
        let answer = self.access()
        DispatchQueue.main.async { result(answer) }
      }
    }
    if #available(iOS 17.0, *) {
      store.requestFullAccessToEvents(completion: done)
    } else {
      store.requestAccess(to: .event, completion: done)
    }
  }

  // MARK: Reading

  private func calendars() -> [[String: Any]] {
    let main = store.defaultCalendarForNewEvents?.calendarIdentifier
    let hicoach = hicoachIds()
    return store.calendars(for: .event).map { calendar in
      [
        "id": calendar.calendarIdentifier,
        "title": calendar.title,
        "default": calendar.calendarIdentifier == main,
        "hicoach": hicoach.contains(calendar.calendarIdentifier),
      ]
    }
  }

  private func events(ids: [String], from: Date, to: Date) -> [[String: Any]] {
    let hicoach = hicoachIds()
    let chosen = store.calendars(for: .event).filter {
      ids.contains($0.calendarIdentifier) && !hicoach.contains($0.calendarIdentifier)
    }
    if chosen.isEmpty || to <= from { return [] }
    let predicate = store.predicateForEvents(withStart: from, end: to, calendars: chosen)
    return store.events(matching: predicate).map { event in
      [
        "calendar": event.calendar?.calendarIdentifier ?? "",
        "starts_at": Self.ms(event.startDate),
        "ends_at": Self.ms(event.endDate),
        "all_day": event.isAllDay,
        "free": event.availability == .free,
        // Not the same as "not free": some calendars can mark neither (.notSupported).
        "busy": event.availability == .busy,
        "out_of_office": event.availability == .unavailable,
        "declined": (event.attendees ?? []).contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }),
        "cancelled": event.status == .canceled,
      ]
    }
  }

  private func hicoachEvents(from: Date, to: Date) -> [[String: Any]] {
    guard let calendar = keptCalendar(), from < to else { return [] }
    let predicate = store.predicateForEvents(withStart: from, end: to, calendars: [calendar])
    return store.events(matching: predicate).compactMap { event in
      guard let url = event.url?.absoluteString else { return nil }
      return [
        "url": url,
        "title": Self.text(event.title),
        "location": Self.text(event.location),
        "notes": Self.text(event.notes),
        "starts_at": Self.ms(event.startDate),
        "ends_at": Self.ms(event.endDate),
      ]
    }
  }

  // MARK: The HiCoach calendar

  private static let keptKey = "hicoach_calendar_ids"
  private static let address = "hicoach://event/"

  /// The identifiers of the calendars HiCoach made (see the class's comment).
  private var kept: [String] {
    get { UserDefaults.standard.stringArray(forKey: Self.keptKey) ?? [] }
    set { UserDefaults.standard.set(newValue, forKey: Self.keptKey) }
  }

  private func hicoachCalendars() -> [EKCalendar] {
    let all = store.calendars(for: .event)
    let ids = Set(kept)
    let known = all.filter { ids.contains($0.calendarIdentifier) }
    if !known.isEmpty { return known }
    let found = all.filter { $0.title == Self.title && $0.allowsContentModifications && onlyHiCoachEvents(in: $0) }
    if !found.isEmpty { kept = found.map { $0.calendarIdentifier } }
    return found
  }

  private func hicoachIds() -> Set<String> {
    Set(hicoachCalendars().map { $0.calendarIdentifier })
  }

  /// Every event from two years back to two years ahead (EventKit searches at
  /// most four years at once) carries a HiCoach address; true for none.
  private func onlyHiCoachEvents(in calendar: EKCalendar) -> Bool {
    let now = Date()
    let twoYears: TimeInterval = 730 * 24 * 60 * 60
    let predicate = store.predicateForEvents(
      withStart: now.addingTimeInterval(-twoYears), end: now.addingTimeInterval(twoYears), calendars: [calendar])
    return store.events(matching: predicate).allSatisfy { $0.url?.absoluteString.hasPrefix(Self.address) ?? false }
  }

  /// The one HiCoach writes into: the last kept one that is on the iPhone.
  private func keptCalendar() -> EKCalendar? {
    let calendars = hicoachCalendars()
    for id in kept.reversed() {
      if let calendar = calendars.first(where: { $0.calendarIdentifier == id }) { return calendar }
    }
    return nil
  }

  private func hicoachCalendar(make: Bool) throws -> EKCalendar? {
    if let calendar = keptCalendar() { return calendar }
    return make ? try makeHiCoachCalendar() : nil
  }

  /// Made in iCloud when the iPhone has iCloud calendars, otherwise on the
  /// iPhone (spec, "Slice 9's choices", where lessons go).
  private func makeHiCoachCalendar() throws -> EKCalendar {
    guard
      let source = iCloudSource()
        ?? store.sources.first(where: { $0.sourceType == .local })
        ?? store.defaultCalendarForNewEvents?.source
    else { throw PhoneCalendarError.noPlace }
    let calendar = EKCalendar(for: .event, eventStore: store)
    calendar.title = Self.title
    calendar.source = source
    try store.saveCalendar(calendar, commit: true)
    kept = kept + [calendar.calendarIdentifier]
    return calendar
  }

  /// EventKit doesn't say which CalDAV account is iCloud: it is known by its
  /// title, "iCloud", or an Apple ID's address.
  private func iCloudSource() -> EKSource? {
    store.sources.first(where: { source in
      let title = source.title.lowercased()
      return source.sourceType == .calDAV
        && (title == "icloud" || ["@icloud.com", "@me.com", "@mac.com"].contains(where: { title.hasSuffix($0) }))
    })
  }

  private func removeHiCoachCalendars(keptOnly: Bool = false) throws {
    let ids = Set(kept)
    let calendars =
      keptOnly
      ? store.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) }
      : hicoachCalendars()
    if calendars.isEmpty { return }
    for calendar in calendars { try store.removeCalendar(calendar, commit: false) }
    try store.commit()
    let gone = Set(calendars.map { $0.calendarIdentifier })
    kept = kept.filter { !gone.contains($0) }
  }

  private func apply(_ args: [String: Any]) throws {
    if args["make_calendar"] as? Bool == true {
      try removeHiCoachCalendars()
      _ = try makeHiCoachCalendar()
    }
    let put = args["put"] as? [[String: Any]] ?? []
    let remove = args["remove"] as? [String] ?? []
    if put.isEmpty && remove.isEmpty { return }
    guard let calendar = try hicoachCalendar(make: true) else { return }
    let predicate = store.predicateForEvents(
      withStart: Self.date(args["from"]), end: Self.date(args["to"]), calendars: [calendar])
    var written: [String: EKEvent] = [:]
    for event in store.events(matching: predicate) {
      if let url = event.url?.absoluteString { written[url] = event }
    }
    for fields in put {
      guard let url = fields["url"] as? String, let address = URL(string: url) else { continue }
      let event = written[url] ?? EKEvent(eventStore: store)
      event.calendar = calendar
      event.title = fields["title"] as? String
      event.location = fields["location"] as? String
      event.notes = fields["notes"] as? String
      event.isAllDay = false
      event.timeZone = Self.singapore
      event.startDate = Self.date(fields["starts_at"])
      event.endDate = Self.date(fields["ends_at"])
      event.url = address
      try store.save(event, span: .thisEvent, commit: false)
      written[url] = event
    }
    for url in remove {
      if let event = written[url] { try store.remove(event, span: .thisEvent, commit: false) }
    }
    try store.commit()
  }

  // MARK: Values

  private static func date(_ value: Any?) -> Date {
    Date(timeIntervalSince1970: ((value as? NSNumber)?.doubleValue ?? 0) / 1000)
  }

  private static func ms(_ date: Date) -> Int {
    Int((date.timeIntervalSince1970 * 1000).rounded())
  }

  private static func text(_ value: String?) -> Any {
    if let value = value { return value }
    return NSNull()
  }
}

enum PhoneCalendarError: Error {
  /// The iPhone has no calendar account HiCoach can make a calendar in.
  case noPlace
}
