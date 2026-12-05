import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_icon.dart';

/// Per-server connection status shown at startup: serverId -> (name, connected?).
typedef StartupServerStatus = Map<String, (String name, bool? connected)>;

/// The startup splash: logo, a status line and each server's connection mark.
///
/// Shared by the connecting splash and the TV loading screen that covers the
/// main screen while libraries preload, so the hand-over between the two
/// shows only the status line changing.
class StartupStatusView extends StatelessWidget {
  const StartupStatusView({super.key, required this.statusMessage, required this.serverStatus});

  final String statusMessage;
  final StartupServerStatus serverStatus;

  /// The splash's server marks as it hands over to the main screen, for the
  /// loading screen to carry on showing.
  static StartupServerStatus handoff = const {};

  Widget _buildStatusText(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Text(
        statusMessage,
        key: ValueKey(statusMessage),
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6)),
      ),
    );
  }

  Widget _buildServerStatusList(BuildContext context) {
    if (serverStatus.isEmpty) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    final dimColor = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
    const successColor = Color(0xFF4CAF50);
    const failColor = Color(0xFFEF5350);

    return Column(
      mainAxisSize: .min,
      children: serverStatus.entries.map((entry) {
        final (name, connected) = entry.value;
        final Widget statusIcon;
        if (connected == null) {
          statusIcon = AppIcon(Symbols.circle_rounded, size: 10, color: dimColor);
        } else if (connected) {
          statusIcon = const AppIcon(Symbols.check_circle_rounded, size: 14, color: successColor);
        } else {
          statusIcon = const AppIcon(Symbols.cancel_rounded, size: 14, color: failColor);
        }
        return Padding(
          key: ValueKey(entry.key),
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: .min,
            children: [
              statusIcon,
              const SizedBox(width: 8),
              Text(name, style: textTheme.bodySmall?.copyWith(color: dimColor)),
            ],
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    const coralColor = Color(0xFFE5A00D);
    final height = MediaQuery.sizeOf(context).height;
    // The stacked layout below hangs its two rows off fixed ±170/180 offsets from the middle, which
    // needs roughly 700 logical pixels of height. A car at a large interface scale — and a phone in
    // landscape — has less than that, and the rows would collide or fall outside the Stack's clip.
    if (height < 700) {
      return ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgPicture.asset('assets/plezy_adaptive_foreground.svg', width: 160, height: 160),
                  _buildStatusText(context),
                  const SizedBox(height: 16),
                  Center(
                    child: serverStatus.isEmpty
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: coralColor),
                          )
                        : _buildServerStatusList(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Stack(
        children: [
          Center(child: SvgPicture.asset('assets/plezy_adaptive_foreground.svg', width: 288, height: 288)),
          Positioned(left: 0, right: 0, bottom: height * 0.5 - 170, child: _buildStatusText(context)),
          Positioned(
            left: 0,
            right: 0,
            top: height * 0.5 + 180,
            child: Center(
              child: serverStatus.isEmpty
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: coralColor),
                    )
                  : _buildServerStatusList(context),
            ),
          ),
        ],
      ),
    );
  }
}
