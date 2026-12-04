import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../navigation/main_screen_scope.dart';
import '../navigation/settings_shortcut.dart';
import '../profiles/active_profile_provider.dart';
import '../profiles/profile.dart';
import '../profiles/profile_activation.dart';
import '../profiles/profile_avatar.dart';
import '../screens/companion_remote/mobile_remote_screen.dart';
import '../screens/profile/profile_switch_screen.dart';
import '../screens/profile/profile_teardown.dart';
import '../utils/dialogs.dart';
import '../utils/platform_detector.dart';
import '../watch_together/watch_together.dart';
import 'app_icon.dart';
import 'app_menu.dart';
import 'companion_remote/remote_session_dialog.dart';
import 'profile_switching_overlay.dart';

/// The profile menu (switch profile, manage profiles, settings, sign out),
/// shared by the Discover toolbar and the TV side rail so both stay in sync.
///
/// [includeSessionActions] adds Refresh, Watch Together and Companion Remote,
/// for surfaces (the TV rail) that have no toolbar to hold their buttons.
List<AppMenuEntry<String>> buildProfileMenuEntries(BuildContext context, {bool includeSessionActions = false}) {
  final activeProvider = context.read<ActiveProfileProvider>();
  final activeProfile = activeProvider.active;
  final theme = Theme.of(context);
  final switchable = activeProvider.profiles.where((p) => p.id != activeProfile?.id).toList();

  return [
    for (final p in switchable)
      AppMenuItem<String>(
        value: '$_profilePrefix${p.id}',
        leading: ProfileAvatar(profile: p, size: 24, avatarUrl: activeProvider.avatarUrlFor(p.id)),
        label: p.displayName,
        trailing: p.isPinProtected
            ? AppIcon(Symbols.lock_rounded, fill: 1, size: 14, color: theme.colorScheme.onSurfaceVariant)
            : null,
      ),
    if (switchable.isNotEmpty) const AppMenuDivider(),
    if (includeSessionActions) ...[
      AppMenuItem<String>(value: _refresh, icon: Symbols.refresh_rounded, label: t.common.refresh),
      AppMenuItem<String>(value: _watchTogether, icon: Symbols.group_rounded, label: t.watchTogether.title),
      AppMenuItem<String>(value: _companionRemote, icon: Symbols.phone_android_rounded, label: t.companionRemote.title),
      const AppMenuDivider(),
    ],
    AppMenuItem<String>(value: _manageProfiles, icon: Symbols.group_rounded, label: t.profiles.sectionTitle),
    AppMenuItem<String>(value: _settings, icon: Symbols.settings_rounded, label: t.common.settings),
    AppMenuItem<String>(value: _logout, icon: Symbols.logout_rounded, label: t.common.logout),
  ];
}

/// Runs the action for a value picked from [buildProfileMenuEntries].
/// [switchProfile] performs a profile switch so callers can show their own
/// progress; it defaults to [switchProfileWithOverlay].
Future<void> handleProfileMenuSelection(
  BuildContext context,
  String value, {
  Future<void> Function(Profile profile)? switchProfile,
}) async {
  switch (value) {
    case _logout:
      final confirm = await showConfirmDialog(
        context,
        title: t.common.logout,
        message: t.messages.logoutConfirm,
        confirmText: t.common.logout,
        isDestructive: true,
      );
      if (confirm && context.mounted) await logoutAllProfiles(context);
    case _manageProfiles:
      unawaited(
        Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const ProfileSwitchScreen())),
      );
    case _settings:
      final openSettings = MainScreenFocusScope.of(context, listen: false)?.openSettings;
      if (openSettings != null) {
        openSettings();
      } else {
        unawaited(Navigator.push(context, buildSettingsRoute()));
      }
    case _refresh:
      MainScreenFocusScope.of(context, listen: false)?.refreshCurrentPage?.call();
    case _watchTogether:
      unawaited(Navigator.push(context, MaterialPageRoute(builder: (_) => const WatchTogetherScreen())));
    case _companionRemote:
      if (PlatformDetector.shouldActAsRemoteHost(context)) {
        unawaited(RemoteSessionDialog.show(context));
      } else {
        unawaited(Navigator.push(context, MaterialPageRoute(builder: (_) => const MobileRemoteScreen())));
      }
    default:
      if (!value.startsWith(_profilePrefix)) return;
      final id = value.substring(_profilePrefix.length);
      final target = context.read<ActiveProfileProvider>().profiles.where((p) => p.id == id).firstOrNull;
      if (target == null) return;
      await (switchProfile ?? (p) => switchProfileWithOverlay(context, p))(target);
  }
}

/// Switches profile behind the full-screen [ProfileSwitchingOverlay], for
/// callers that have no screen-level overlay of their own.
Future<void> switchProfileWithOverlay(BuildContext context, Profile profile) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final entry = OverlayEntry(builder: (_) => const ProfileSwitchingOverlay());
  overlay.insert(entry);
  try {
    await switchProfileFromUi(context, profile);
  } finally {
    entry.remove();
  }
}

const _profilePrefix = 'profile:';
const _refresh = 'refresh';
const _watchTogether = 'watch_together';
const _companionRemote = 'companion_remote';
const _manageProfiles = 'manage_profiles';
const _settings = 'settings';
const _logout = 'logout';
