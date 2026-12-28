import 'package:shared_models/shared_models.dart';

import '../app/providers.dart';
import 'admin_routes.dart';

/// Where a navigation may go. Pure; re-evaluated on every navigation and
/// whenever the access state changes. Not a security control: the backend
/// authorizes every request.
abstract final class AdminRouteGuard {
  /// [from] is the section the user was heading to before being sent to the
  /// start-up or sign-in screen (the `from` query parameter). It is what
  /// keeps the open section across a page reload: the address still names
  /// the section, the session check passes through `/splash`, and the user
  /// lands where they were.
  static String? redirect({
    required AccessState access,
    required String path,
    String? from,
    String? tab,
    bool welcomeFirst = true,
    bool choosePending = false,
    bool hasFleetTicket = false,
  }) {
    if (path == AdminRoutes.staffInvitation) return null;
    // The page asked for, with its tab when it is one record's page (the
    // "View Details" link of a WhatsApp message).
    final here = tab != null && _isRecord(path) ? '$path?tab=$tab' : path;
    switch (access.level) {
      case AccessLevel.signedOut:
        // A Fleet-only person has no Abra Travels session: they may only
        // view the entity selector, never any Abra Travels admin page.
        if (hasFleetTicket) {
          return path == AdminRoutes.chooseSystem
              ? null
              : AdminRoutes.chooseSystem;
        }
        // The welcome page comes first ([welcomeFirst]: someone who opened
        // the app signed out); its buttons lead to sign-in. Both
        // keep the section the user was heading to.
        return path == AdminRoutes.signIn || path == AdminRoutes.welcome
            ? null
            : _remembering(
                welcomeFirst ? AdminRoutes.welcome : AdminRoutes.signIn,
                _sectionOf(here) ?? from,
              );
      case AccessLevel.pending:
        // Waiting for the session check or the permissions.
        return path == AdminRoutes.splash
            ? null
            : _remembering(AdminRoutes.splash, _sectionOf(here) ?? from);
      case AccessLevel.notStaff:
      case AccessLevel.mfaSetupRequired:
      case AccessLevel.passwordChangeRequired:
      case AccessLevel.failed:
        // One explanatory screen; no management screen is reachable.
        return path == AdminRoutes.home ? null : AdminRoutes.home;
      case AccessLevel.granted:
        // One admin sign-in: right after sign-in, an admin who may open more
        // than one system chooses first. The choice page itself decides (it
        // passes straight on when there is only one).
        if (path == AdminRoutes.chooseSystem) return null;
        if (choosePending &&
            (path == AdminRoutes.splash ||
                path == AdminRoutes.signIn ||
                path == AdminRoutes.welcome ||
                path == AdminRoutes.home)) {
          // The page asked for (a "View Details" link) waits for the choice.
          return _remembering(AdminRoutes.chooseSystem, from);
        }
        if (path == AdminRoutes.splash ||
            path == AdminRoutes.signIn ||
            path == AdminRoutes.welcome) {
          final remembered = _sectionOf(from);
          if (remembered != null && canOpen(access, remembered)) {
            return remembered;
          }
          return firstSection(access) ?? AdminRoutes.home;
        }
        if (path == AdminRoutes.home) return firstSection(access);
        return null;
    }
  }

  /// [path] when it is one of the sections, or one record's page inside a
  /// section, otherwise null. Anything else (an outside address, a made-up
  /// path) is never remembered.
  static String? _sectionOf(String? path) {
    if (path == null) return null;
    if (AdminRoutes.sections.contains(path) || AdminRoutes.isCommon(path)) {
      return path;
    }
    return _record.hasMatch(path) &&
            AdminRoutes.sections.contains(
              AdminRoutes.sectionOf(path.split('?').first),
            )
        ? path
        : null;
  }

  /// A record is named by its id, or an SOS by its alert number
  /// (`/sos/<alert number>`, the link in the WhatsApp message).
  static final RegExp _record = RegExp(
    r'^/([a-z-]+/[a-f0-9]{24}|sos/SOS-[0-9]{4}-[0-9]+)(\?tab=[a-z]+)?$',
  );

  static bool _isRecord(String path) => _record.hasMatch(path);

  static String _remembering(String location, String? section) =>
      _sectionOf(section) == null
      ? location
      : Uri(
          path: location,
          queryParameters: <String, String>{
            AdminRoutes.fromParameter: section!,
          },
        ).toString();

  /// The first section the user may open, or null when there is none.
  static String? firstSection(AccessState access) {
    for (final section in AdminRoutes.sections) {
      if (canOpen(access, section)) return section;
    }
    return null;
  }

  /// Whether the user may open [path]. Unknown paths are not allowed.
  static bool canOpen(AccessState access, String path) {
    // The page itself shows "no access" when Corporate Travels gives none.
    if (AdminRoutes.isCommon(path)) {
      return access.user?.userType == UserType.staff;
    }
    final section = AdminRoutes.sectionOf(path);
    if ((section == AdminRoutes.kycConfiguration ||
            section == AdminRoutes.customers) &&
        access.user?.userType != UserType.staff) {
      return false;
    }
    if (AdminRoutes.openToAllStaff.contains(section)) {
      return true;
    }
    final permission = AdminRoutes.requiredPermission[section];
    return permission != null && access.can(permission);
  }
}
