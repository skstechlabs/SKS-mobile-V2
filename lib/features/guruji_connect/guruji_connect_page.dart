import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/sks_cache_manager.dart';
import '../../core/widgets/bottom_chrome.dart';

class GurujiConnectPage extends StatelessWidget {
  const GurujiConnectPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('help_support'),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: colors.accentText,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: context.tr('back'),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SingleChildScrollView(
        // Task 30.9 (Requirement 12.7): clears the device's own bottom inset
        // so the contact footer's last link is never under the home
        // indicator or Android's navigation bar.
        padding: EdgeInsets.only(bottom: bottomContentInset(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              // child: Column(
              //   crossAxisAlignment: CrossAxisAlignment.start,
              //   children: [
              //     Text(
              //       context.tr('guruji_connect'),
              //       style: Theme.of(context).textTheme.displayMedium?.copyWith(
              //             fontSize: 28,
              //             fontWeight: FontWeight.bold,
              //           ),
              //     ),
              //     const SizedBox(height: 4),
              //     Text(
              //       context.tr('direct_spiritual_guidance'),
              //       style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              //             color: contentTextSecondary(context),
              //           ),
              //     ),
              //   ],
              // ),
            ),
            _buildContactFooter(context),
          ],
        ),
      ),
    );
  }

  Widget _buildContactFooter(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      margin: EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        // The footer used to fade between `Colors.grey[50]` and `[100]`,
        // a near-white sheet that stayed near-white over dark content. It
        // is now the canvas-to-surface step of the elevation ladder, which
        // is the same soft lift in light and in dark.
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colors.background, colors.surface],
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Organization Logo/Title
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          color: contentSurface(context),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: colors.shadowColor,
                              blurRadius: 20,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: CachedNetworkImage(
                            imageUrl: AppConstants.gurujiLogoUrl,
                            width: 120,
                            height: 120,
                            fit: BoxFit.cover,
                            cacheManager: SksCacheManager(),
                            placeholder: (context, url) => Container(
                              color: colors.surfaceElevated,
                              child: Center(
                                child: CircularProgressIndicator(
                                  color: colors.primary,
                                ),
                              ),
                            ),
                            errorWidget: (context, url, error) => Container(
                              color: colors.surfaceElevated,
                              child: Icon(
                                Icons.person,
                                size: 60,
                                color: colors.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: 16),
                      Text(
                        AppConstants.organizationName,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: colors.accentText,
                          letterSpacing: 0.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 12),
                      // Padding(
                      //   padding: EdgeInsets.symmetric(horizontal: 20),
                      //   child: Text(
                      //     AppConstants.organizationDescription,
                      //     style: TextStyle(
                      //       fontSize: 14,
                      //       height: 1.6,
                      //       color: contentTextSecondary(context),
                      //       letterSpacing: 0.2,
                      //     ),
                      //     textAlign: TextAlign.center,
                      //   ),
                      // ),
                    ],
                  ),
                ),

                SizedBox(height: 40),

                // Contact Info Section
                Text(
                  context.tr('contact_us'),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: contentTextPrimary(context),
                  ),
                ),
                SizedBox(height: 20),

                // Email
                InkWell(
                  onTap: () async {
                    try {
                      final uri =
                          Uri.parse('mailto:${AppConstants.contactEmail}');
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    } catch (e) {
                      debugPrint('Error launching email: $e');
                    }
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.email_outlined,
                            color: colors.primary,
                            size: 20,
                          ),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            AppConstants.contactEmail,
                            style: TextStyle(
                              fontSize: 14,
                              color: contentTextPrimary(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Call Us
                InkWell(
                  onTap: () async {
                    try {
                      final uri = Uri.parse('tel:${AppConstants.contactPhone}');
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    } catch (e) {
                      debugPrint('Error launching phone: $e');
                    }
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.phone_outlined,
                            color: colors.primary,
                            size: 20,
                          ),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.tr('call_us'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: contentTextSecondary(context),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                AppConstants.contactPhone,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: contentTextPrimary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // WhatsApp
                InkWell(
                  onTap: () async {
                    try {
                      final uri = Uri.parse(AppConstants.whatsappUrl);
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    } catch (e) {
                      debugPrint('Error launching WhatsApp: $e');
                    }
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            // token-exempt: WhatsApp brand green
                            color: Color(0xFF25D366).withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.chat,
                            // token-exempt: WhatsApp brand green
                            color: Color(0xFF25D366),
                            size: 20,
                          ),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.tr('whatsapp_us'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: contentTextSecondary(context),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                AppConstants.whatsappNumber,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: contentTextPrimary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Address — Himalaya Ashram
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.location_on_outlined,
                          color: colors.primary,
                          size: 20,
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Himalaya Ashram',
                              style: TextStyle(
                                fontSize: 12,
                                color: contentTextSecondary(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              AppConstants.contactAddress,
                              style: TextStyle(
                                fontSize: 14,
                                color: contentTextPrimary(context),
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Address — Karnataka Ashram
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.location_on_outlined,
                          color: colors.primary,
                          size: 20,
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Karnataka Ashram',
                              style: TextStyle(
                                fontSize: 12,
                                color: contentTextSecondary(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              AppConstants.karnatakaAddress,
                              style: TextStyle(
                                fontSize: 14,
                                color: contentTextPrimary(context),
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: 32),

                // Social Media Links
                Center(
                  child: Column(
                    children: [
                      Text(
                        context.tr('connect_with_us'),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: contentTextPrimary(context),
                        ),
                      ),
                      SizedBox(height: 16),
                      // A Wrap, not a Row (Requirement 7.5): the four brand
                      // tiles keep their natural width and the 16lp gaps they
                      // already had, so the single centred line is unchanged
                      // while they fit — and the last tiles flow onto a
                      // second line instead of overflowing once the OS font
                      // size widens the Telugu/English labels.
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          // Facebook
                          InkWell(
                            onTap: () async {
                              try {
                                final uri = Uri.parse(AppConstants.facebookUrl);
                                await launchUrl(uri,
                                    mode: LaunchMode.externalApplication);
                              } catch (e) {
                                debugPrint('Error launching Facebook: $e');
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                // token-exempt: Facebook brand mark
                                color: Color(0xFF1877F2),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    // token-exempt: Facebook brand mark
                                    color: Color(0xFF1877F2).withValues(alpha: 0.3),
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.facebook,
                                // token-exempt: glyph of a brand mark
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                          ),

                          // Instagram
                          InkWell(
                            onTap: () async {
                              try {
                                final uri =
                                    Uri.parse(AppConstants.instagramUrl);
                                await launchUrl(uri,
                                    mode: LaunchMode.externalApplication);
                              } catch (e) {
                                debugPrint('Error launching Instagram: $e');
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    // token-exempt: Instagram brand mark
                                    Color(0xFF833AB4),
                                    // token-exempt: Instagram brand mark
                                    Color(0xFFC13584),
                                    // token-exempt: Instagram brand mark
                                    Color(0xFFE1306C),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    // token-exempt: Instagram brand mark
                                    color: Color(0xFFE1306C).withValues(alpha: 0.3),
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.camera_alt,
                                // token-exempt: glyph of a brand mark
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                          ),

                          // YouTube (Telugu channel)
                          InkWell(
                            onTap: () async {
                              try {
                                final uri =
                                    Uri.parse(AppConstants.youtubeChannelUrl);
                                await launchUrl(uri,
                                    mode: LaunchMode.externalApplication);
                              } catch (e) {
                                debugPrint('Error launching YouTube: $e');
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                // token-exempt: YouTube brand mark
                                color: Color(0xFFFF0000),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    // token-exempt: YouTube brand mark
                                    color: Color(0xFFFF0000).withValues(alpha: 0.3),
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.play_arrow,
                                      // token-exempt: glyph of a brand mark
                                      color: Colors.white,
                                      size: 12),
                                  SizedBox(height: 2),
                                  Text('Telugu',
                                      style: TextStyle(
                                          // token-exempt: brand mark label
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),

                          // YouTube (English channel)
                          InkWell(
                            onTap: () async {
                              try {
                                final uri = Uri.parse(
                                    AppConstants.youtubeEnglishChannelUrl);
                                await launchUrl(uri,
                                    mode: LaunchMode.externalApplication);
                              } catch (e) {
                                debugPrint(
                                    'Error launching YouTube English: $e');
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                // token-exempt: YouTube brand mark
                                color: Color(0xFFCC0000),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    // token-exempt: YouTube brand mark
                                    color: Color(0xFFCC0000).withValues(alpha: 0.3),
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.play_arrow,
                                      // token-exempt: glyph of a brand mark
                                      color: Colors.white,
                                      size: 12),
                                  SizedBox(height: 2),
                                  Text('English',
                                      style: TextStyle(
                                          // token-exempt: brand mark label
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Copyright Section
          Container(
            padding: EdgeInsets.symmetric(vertical: 20),
            decoration: BoxDecoration(
              // Was a `Colors.grey[200]` bar over a `[300]` rule; now the
              // elevated surface step with the palette's own divider.
              color: colors.surfaceElevated,
              border: Border(
                top: BorderSide(color: colors.divider, width: 1),
              ),
            ),
            child: Center(
              child: Text(
                '© ${DateTime.now().year} ${AppConstants.organizationName}. ${context.tr('all_rights_reserved')}',
                style: TextStyle(
                  fontSize: 12,
                  color: contentTextSecondary(context),
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
