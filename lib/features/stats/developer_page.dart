import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';

/// About the person who made PlaySir.
abstract final class DeveloperInfo {
  static const String name = 'Swadheen Islam Robi';
  static const String role = 'Developer of PlaySir';
  static const String department =
      'Department of Computer Science & Engineering';
  static const String university = 'Leading University';
  static const String location = 'Sylhet, Bangladesh';
  static const String photo = 'assets/developer/robi-full.webp';
  static const String avatar = 'assets/developer/robi.webp';

  static const List<(IconData, String, String, String)> links = [
    (
      Icons.facebook_rounded,
      'Facebook',
      'sherlock.sir1',
      'https://www.facebook.com/sherlock.sir1/',
    ),
    (
      Icons.code_rounded,
      'GitHub',
      'swadheen01',
      'https://github.com/swadheen01',
    ),
    (
      Icons.work_outline_rounded,
      'LinkedIn',
      'swadheen01',
      'https://www.linkedin.com/in/swadheen01/',
    ),
    (
      Icons.language_rounded,
      'Website',
      'lucsefest.com/developer',
      'https://lucsefest.com/developer',
    ),
  ];
}

/// "Developer" entry for the settings lists.
class DeveloperTile extends StatelessWidget {
  const DeveloperTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const CircleAvatar(
        radius: 18,
        backgroundImage: AssetImage(DeveloperInfo.avatar),
      ),
      title: const Text('Developer'),
      subtitle: const Text(DeveloperInfo.name),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const DeveloperPage())),
    );
  }
}

class DeveloperPage extends StatelessWidget {
  const DeveloperPage({super.key});

  Future<void> _open(BuildContext context, String url) async {
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) showToast(context, "Couldn't open $url");
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final photoSize = (width * 0.56).clamp(160.0, 260.0);
    final muted = scheme.onSurface.withValues(alpha: 0.7);

    return GlassPage(
      appBar: AppBar(
        title: const Text('Developer'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, shellBottomPadding(context)),
        children: [
          Center(
            child: Container(
              width: photoSize,
              height: photoSize,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [scheme.primary, scheme.tertiary],
                ),
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.4),
                    blurRadius: 36,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipOval(
                child: Image.asset(
                  DeveloperInfo.photo,
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -0.6),
                  cacheWidth:
                      (photoSize * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            DeveloperInfo.name,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            DeveloperInfo.role,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(color: scheme.primary),
          ),
          const SizedBox(height: 20),
          GlassPanel(
            blur: false,
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.school_rounded),
                  title: const Text(DeveloperInfo.university),
                  subtitle: Text(
                    DeveloperInfo.department,
                    style: TextStyle(color: muted),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.location_on_outlined),
                  title: const Text(DeveloperInfo.location),
                ),
                ListTile(
                  leading: const Icon(Icons.music_note_rounded),
                  title: const Text('PlaySir'),
                  subtitle: Text(
                    'Designed and built PlaySir, an offline music player',
                    style: TextStyle(color: muted),
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader(
            'Find me on',
            padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
          ),
          GlassPanel(
            blur: false,
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final (icon, label, handle, url) in DeveloperInfo.links)
                  ListTile(
                    leading: Icon(icon, color: scheme.primary),
                    title: Text(label),
                    subtitle: Text(handle, style: TextStyle(color: muted)),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => _open(context, url),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Made with ♥ in Sylhet',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}
