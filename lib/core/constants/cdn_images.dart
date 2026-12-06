/// CDN Image URLs Mapping
/// All images are hosted on Cloudflare CDN for optimal performance
class CdnImages {
  static const String _baseUrl = 'https://imagedelivery.net/JNNt29TDY0xWT64sZ4K8wQ';
  
  // Core App Images (Keep as assets - critical for app launch)
  static const String logoAsset = 'assets/images/Guruji_logo.JPG';
  
  // Home screen hero/dashboard banner — previously a bare literal in
  // home_page.dart, not preloaded with the rest of the "critical images"
  // list; see ImagePreloaderService.preloadCriticalImages (direct feature
  // request: "Home screen image also should be pre-loaded").
  static const String homeHeroImage =
      'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/mobile/Guruji_dashboard.png';

  // Main Images - CDN URLs
  static const String guruji = '$_baseUrl/f30a1be3-73ca-4e16-c569-7dbcdab40200/public';
  static const String gurujiLogo = '$_baseUrl/e0220a2b-4a2f-4f47-3d7f-1b738c940300/public';
  static const String gurujiMeditation = '$_baseUrl/7aa53ff0-74aa-4899-f302-f266de90a400/public';
  static const String gurujiSmile = '$_baseUrl/0e3f2822-9484-4459-4d13-614155030500/public';
  static const String kallaBairava = '$_baseUrl/a1f20499-9b0c-42ac-260f-1e026b9a5000/public';
  static const String kundalini = '$_baseUrl/d217ca22-e83e-4fd3-194e-8624734dd700/public';
  static const String meditation = '$_baseUrl/0fe562b7-d18d-4ff7-c2ab-6515b93c9300/public';
  static const String chakras = '$_baseUrl/4f1ddd25-dddf-4b46-44da-1e5890ce8e00/public';
  static const String shivaratri = '$_baseUrl/662a34c7-d32b-4fe2-c1de-a4a8b5591900/public';
  
  // Chakra Images - CDN URLs
  static const String muladhara = '$_baseUrl/be9479ca-8737-4634-fc9b-551ff265b700/public';
  static const String swadhisthana = '$_baseUrl/9a4e2191-cf76-4db5-284f-166e91393600/public';
  static const String manipura = '$_baseUrl/21e14fad-a781-400f-62f5-05f4e660a800/public';
  static const String anahatha = '$_baseUrl/163faac1-565f-4ce9-e404-5847d8c4d900/public';
  static const String vishuddha = '$_baseUrl/5638f518-cf4e-4907-4ea8-1461c97e9800/public';
  static const String ajna = '$_baseUrl/cbda3722-bf20-497e-4336-4fe7cd0d6c00/public';
  static const String sahasrara = '$_baseUrl/9eb84fdc-17e5-46da-dc7a-d38d26014700/public';
  
  // Daily Wisdom Images - CDN URLs
  static const String guruji25 = '$_baseUrl/d0da59a6-1a48-4f0c-9628-36d013e6b400/public';
  static const String guruji26 = '$_baseUrl/f18ff032-4ab6-47a0-c40b-01de26fc2200/public';
  static const String guruji30 = '$_baseUrl/d82f348e-6b86-4be8-31c9-565ef2112300/public';
  static const String guruji32 = '$_baseUrl/238879d8-5b8d-473d-5061-cb28c7e2b700/public';
  
  // Chakra Slide Images - CDN URLs
  static const String chakraSlide1 = chakras;           // Cover
  static const String chakraSlide2 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/chakras/what%20are%20chakras.png';         // What Are Chakras
  static const String chakraSlide3 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/chakras/chakars%20-%20Chakra%20awakening%20Vs%20Kundalini%20awakening.png';        // Activation vs Awakening
  static const String chakraSlide4 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/chakras/How%20does%20Kundalini%20Rise.png';  // How Kundalini Rises
  static const String chakraSlide5 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/chakras/Blocks%2C%20balance%20and%20the%20opening%20of%20the%20chakras.png';          // Blocks & Balance
  static const String chakraSlide6 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/chakras/Physical%20experiences%20during%20Spiritual%20Practice.png';       // Physical Experiences

  // Kundalini Slide Images - CDN URLs
  static const String kundaliniSlide1 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kundalini/the%20science%20of%20kundalini%20awakening%20-%20main%20pic.png';         // Cover
  static const String kundaliniSlide2 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kundalini/kundalini%20-%20the%20science%20of%20kundalini%20awakening.png';         // Primordial Energy
  static const String kundaliniSlide3 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kundalini/kundalini%20-%20A%20sacred%20science%20and%20inner%20technology.png';        // Inner Technology
  static const String kundaliniSlide4 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kundalini/kundalini%20-%20The%20journey%20through%20the%20seven%20chakras.png';           // Seven Chakras
  static const String kundaliniSlide5 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kundalini/chakars%20-%20Chakra%20awakening%20Vs%20Kundalini%20awakening.png';  // Path of Awakening
  static const String kundaliniSlide6 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kundalini/Safe%2C%20simple%20and%20for%20every%20seeker.png';          // Safe for Every Seeker
  
  // Gurudev Slide Images - CDN URLs
  static const String guruJourneySlide1 = guruji;           // Cover — Guruji main  
  static const String guruJourneySlide2 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/about_gurudev/About%20Gurudev%20born%20with%20awakened%20Kundalini%20.png'; // Awakening (age 8)
  static const String guruJourneySlide3 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/about_gurudev/Divine%20Encounter%20at%20Srisailam.png';       // Srisailam (age 13)
  static const String guruJourneySlide4 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/about_gurudev/about%20gurudev%20-%20attainment%20of%20enlightenment.png';       // Enlightenment / Sadhana
  static const String guruJourneySlide5 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/about_gurudev/about%20gurudev%20founding%20sks.jpeg';         // Founding SKS mission
  static const String guruJourneySlide6 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/about_gurudev/about%20gurudev%20-%20bestowing%20shaktipatam%20and%20shivapatham.png';      // Gift of Grace
  static const String guruJourneyYouTubeSlide = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/about_gurudev/about%20gurudev%20youtube%20page.png'; // YouTube slide background

  // ── Onboarding Slide Images — update these URLs to change onboarding screens ──
  static const String onboardingImage1 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/onboarding/onboarding-img-1.png';  // Slide 1 · Welcome
  static const String onboardingImage2 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/onboarding/onboarding-img-2.png';   // Slide 2 · Gurudev
  static const String onboardingImage3 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/onboarding/onboarding-img-3.png';            // Slide 3 · Kundalini
  static const String onboardingImage4 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/onboarding/onboarding-img-4.jpeg';    // Slide 4 · Classes
  static const String onboardingImage5 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/onboarding/onboarding-img-5.png';           // Slide 5 · Meditation Timer
  static const String onboardingImage6 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/onboarding/onboarding-img-6.png';          // Slide 6 · Bhajans
  static const String onboardingImage7 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/onboarding/onboarding-img-7.png';             // Slide 7 · Begin

  // ── Kalpataru Slide Images — update these URLs to change kalpataru slides ──
  static const String kalpataruSlide1 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/kalpataru-image.png';  // Slide 1 · Cover
  static const String kalpataruSlide2 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/kalpataru-image.png';  // Slide 2 · CTA
  static const String kalpataruSlide3 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/Welcome%20to%20kalpataru%20.png';  // Slide 3 · Introduction
  static const String kalpataruSlide4 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/The%20principle%2C%20Shiva%20and%20Shakti%2C%20the%20foundation..png';  // Slide 4 · Principle
  static const String kalpataruSlide5 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/Shift%20your%20frequency%2C%20transform%20your%20reality..png';  // Slide 5 · How It Works
  static const String kalpataruSlide6 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/Healing%20at%20the%20Absolute%20Root.png';  // Slide 6 · Transformation
  static const String kalpataruSlide7 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/become%20the%20conscious%20creator%20of%20your%20destiny..png';  // Slide 7 · Manifestation
  static const String kalpataruSlide8 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/Benefits%20-%20What%20Kalpataru%20brings.png';  // Slide 8 · Benefits
  static const String kalpataruSlide9 = 'https://pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev/sks-mobile-app-guruji-images/kalpataru/social%20proof.png';  // Slide 9 · Proof & Experiences
  
  static const String blissCenter = 'https://imagedelivery.net/JNNt29TDY0xWT64sZ4K8wQ/bliss-center-id/public'; // TODO: Add actual ID
  static const String guruPoornima2025 = 'https://imagedelivery.net/JNNt29TDY0xWT64sZ4K8wQ/guru-poornima-id/public'; // TODO: Add actual ID
  static const String mahaSivaratri2025 = 'https://imagedelivery.net/JNNt29TDY0xWT64sZ4K8wQ/maha-sivaratri-id/public'; // TODO: Add actual ID
  static const String sks8thAnniversary = 'https://imagedelivery.net/JNNt29TDY0xWT64sZ4K8wQ/sks-8th-id/public'; // TODO: Add actual ID
  static const String vastraDaanam = 'https://imagedelivery.net/JNNt29TDY0xWT64sZ4K8wQ/vastra-daanam-id/public'; // TODO: Add actual ID
  
  // Image mapping for easy reference
  static const Map<String, String> imageMap = {
    // Main images
    'Guruji.JPG': guruji,
    'Guruji_logo.JPG': gurujiLogo,
    'Guruji_Meditation.PNG': gurujiMeditation,
    'Guruji_smile.jpeg': gurujiSmile,
    'kalla_bairava.jpeg': kallaBairava,
    'kundalini.jpg': kundalini,
    'meditation.jpg': meditation,
    'chakras.jpg': chakras,
    'Shivaratri.png': shivaratri,
    
    // Chakras
    'Muladhara.png': muladhara,
    'Swadhisthana.png': swadhisthana,
    'Manipura.png': manipura,
    'Anahatha.png': anahatha,
    'Vishuddha.png': vishuddha,
    'Ajna.png': ajna,
    'Sahasrara.png': sahasrara,
    
    // Daily wisdom
    'Guruji_25.webp': guruji25,
    'Guruji_26.webp': guruji26,
    'Guruji_30.webp': guruji30,
    'Guruji_32.jpeg': guruji32,
  };
  
  /// Get CDN URL for an image by filename
  static String? getUrl(String filename) {
    return imageMap[filename];
  }
  
  /// Check if an image should be loaded from CDN
  static bool isCdnImage(String path) {
    return path.startsWith('http://') || path.startsWith('https://');
  }

  /// All URLs that are safe to bulk-sync via `AssetSyncService` — excludes
  /// the 5 known-placeholder constants below (each already commented
  /// '// TODO: Add actual ID') and the same-URL aliases (guruJourneySlide1
  /// == guruji, chakraSlide1 == chakras, kalpataruSlide2 == kalpataruSlide1)
  /// to avoid a double-fetch of an identical URL. Any new real CdnImages
  /// field must be added here to be picked up by the background sync.
  static const List<String> syncableImageUrls = [
    homeHeroImage, guruji, gurujiLogo, gurujiMeditation, gurujiSmile,
    kallaBairava, kundalini, meditation, chakras, shivaratri,
    muladhara, swadhisthana, manipura, anahatha, vishuddha, ajna, sahasrara,
    guruji25, guruji26, guruji30, guruji32,
    chakraSlide2, chakraSlide3, chakraSlide4, chakraSlide5, chakraSlide6,
    kundaliniSlide1, kundaliniSlide2, kundaliniSlide3, kundaliniSlide4,
    kundaliniSlide5, kundaliniSlide6,
    guruJourneySlide2, guruJourneySlide3, guruJourneySlide4,
    guruJourneySlide5, guruJourneySlide6, guruJourneyYouTubeSlide,
    onboardingImage1, onboardingImage2, onboardingImage3, onboardingImage4,
    onboardingImage5, onboardingImage6, onboardingImage7,
    kalpataruSlide1, kalpataruSlide3, kalpataruSlide4, kalpataruSlide5,
    kalpataruSlide6, kalpataruSlide7, kalpataruSlide8, kalpataruSlide9,
    // Deliberately excluded: blissCenter, guruPoornima2025, mahaSivaratri2025,
    // sks8thAnniversary, vastraDaanam — known-invalid placeholder URLs.
    // guruJourneySlide1/chakraSlide1/kalpataruSlide2 are aliases of
    // guruji/chakras/kalpataruSlide1 already listed above — not duplicated
    // to avoid a double-fetch of the identical URL.
  ];
}
