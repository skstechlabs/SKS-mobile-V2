import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/services/localization_service.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/bottom_chrome.dart';
import 'about_widgets.dart';

/// Google Maps links for the places that have one.
const String kKarnatakaAshramMapsUrl =
    'https://maps.app.goo.gl/nj2TehW5iiufUAtz5?g_st=aw';
const String kBlissCentreMapsUrl = 'https://maps.app.goo.gl/Ajy211MdBCmHwCFN7';

/// Our Ashrams: the Himalayas Ashram, the Hyderabad/Karnataka Ashram and the
/// Bliss Centre, with an "Open in Google Maps" button where a link exists.
class AshramsPage extends StatelessWidget {
  const AshramsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: contentBackground(context),
      appBar: aboutAppBar(context, context.tr('about_ashrams_title')),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding:
            EdgeInsets.fromLTRB(16, 0, 16, 28 + bottomContentInset(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: DivineGlow(
                size: 104,
                child: GoldRingCircle(
                  diameter: 104,
                  child:
                      Icon(kAshramsIcon, size: 64, color: colors.secondary),
                ),
              ),
            ),
            Text(
              context.tr('about_ashrams_title'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.accentText,
                  ),
            ),
            const SizedBox(height: 14),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 40),
              child: GoldOrnament(),
            ),
            const SizedBox(height: 20),
            _PlaceCard(
              icon: Icons.landscape,
              name: context.tr('ashram_himalayas_name'),
              address: context.tr('ashram_himalayas_address'),
            ),
            const SizedBox(height: 16),
            _PlaceCard(
              icon: Icons.temple_hindu,
              name: context.tr('ashram_karnataka_name'),
              address: context.tr('ashram_karnataka_address'),
              extra: context.tr('ashram_karnataka_distance'),
              mapsUrl: kKarnatakaAshramMapsUrl,
            ),
            const SizedBox(height: 28),
            Text(
              context.tr('bliss_centres_title'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.accentText,
                  ),
            ),
            const SizedBox(height: 12),
            _PlaceCard(
              icon: Icons.self_improvement,
              name: context.tr('bliss_centre_name'),
              address: context.tr('bliss_centre_address'),
              mapsUrl: kBlissCentreMapsUrl,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceCard extends StatelessWidget {
  const _PlaceCard({
    required this.icon,
    required this.name,
    required this.address,
    this.extra,
    this.mapsUrl,
  });

  final IconData icon;
  final String name;
  final String address;
  final String? extra;
  final String? mapsUrl;

  Future<void> _openMaps(BuildContext context) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String failed = context.tr('maps_open_failed');
    bool opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(mapsUrl!),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final TextStyle? body = Theme.of(context).textTheme.bodyMedium?.copyWith(
          height: 1.6,
          color: colors.onParchment,
        );
    return AboutPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: colors.accentGradientStops),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: colors.onAccent, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.accentText,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.parchment,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InfoLine(
                  icon: Icons.location_on,
                  text: address,
                  style: body,
                  iconColor: colors.accentText,
                ),
                if (extra != null) ...[
                  const SizedBox(height: 10),
                  _InfoLine(
                    icon: Icons.directions_car,
                    text: extra!,
                    style: body,
                    iconColor: colors.accentText,
                  ),
                ],
              ],
            ),
          ),
          if (mapsUrl != null) ...[
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: () => _openMaps(context),
              icon: const Icon(Icons.map),
              label: Text(
                context.tr('open_in_maps'),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.icon,
    required this.text,
    required this.style,
    required this.iconColor,
  });

  final IconData icon;
  final String text;
  final TextStyle? style;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 20, color: iconColor),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}
