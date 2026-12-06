import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import '../models/audio_model.dart';
import '../constants/app_env.dart';
import '../services/data_cache_service.dart';
import '../services/persistent_cache_service.dart';

class AudioRepository {
  late final Dio _dio;

  AudioRepository() {
    // Initialize Dio for public API calls (no authentication)
    String baseUrl = AppEnv.apiBaseUrl.isNotEmpty 
        ? AppEnv.apiBaseUrl 
        : 'https://app.sivakundalini.org';
    
    _dio = Dio(BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
      headers: {
        'Content-Type': 'application/json',
      },
    ));

    // SSL certificate handling + DNS bypass
    if (!kIsWeb) {
      const serverIp   = '49.50.115.146';
      const serverHost = 'app.sivakundalini.org';

      (_dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
        final client = HttpClient();
        client.connectionTimeout    = const Duration(seconds: 15);
        client.idleTimeout          = const Duration(seconds: 120);
        client.maxConnectionsPerHost = 8;
        client.badCertificateCallback = (X509Certificate cert, String host, int port) {
          if (host == serverIp ||
              host.contains('sivakundalini.org') ||
              host.contains('r2.dev')) return true;
          if (kDebugMode) return true;
          return false;
        };
        return client;
      };

      _dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.host == serverHost) {
            options.headers['Host'] = serverHost;
            options.baseUrl = options.baseUrl
                .replaceAll(serverHost, serverIp);
          }
          handler.next(options);
        },
      ));
    }

    // Add logging interceptor
    _dio.interceptors.add(LogInterceptor(
      requestBody: true,
      responseBody: true,
      error: true,
      logPrint: (obj) => debugPrint('[AudioRepository] $obj'),
    ));
  }

  // Fetch all audio files (PUBLIC - no auth required)
  Future<List<AudioModel>> fetchAllAudios({bool forceRefresh = false}) async {
    // Check cache first (unless force refresh)
    if (!forceRefresh) {
      final cached = DataCacheService().get<List<AudioModel>>(CacheKeys.audios);
      if (cached != null) {
        debugPrint('📦 [AudioRepository] Using cached audios (${cached.length} items)');
        return cached;
      }
    }

    try {
      debugPrint('[AudioRepository] Fetching all audios from /api/audios');
      final response = await _dio.get(
        '/api/audios',
        options: Options(
          headers: forceRefresh ? {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
          } : null,
        ),
      );
      
      debugPrint('[AudioRepository] Response status: ${response.statusCode}');
      debugPrint('[AudioRepository] Response data: ${response.data}');
      
      // Check for 'audios' field (new format) or 'data' field (old format for backward compatibility)
      if (response.data['success'] == true) {
        final List<dynamic>? audioList = 
            (response.data['audios'] ?? response.data['data']) as List<dynamic>?;
        
        if (audioList != null && audioList.isNotEmpty) {
          debugPrint('[AudioRepository] Found ${audioList.length} audios');
          final audios = audioList.map((json) => AudioModel.fromJson(json)).toList();
          
          // Cache the successful response
          DataCacheService().set(CacheKeys.audios, audios, ttl: const Duration(minutes: 5));

          // Also persist to disk so the catalog metadata survives a genuinely
          // offline relaunch (DataCacheService's in-memory L1 is lost on
          // restart, and its disk fallback only persists Map payloads — a
          // List<AudioModel> never qualifies). Map `audios` through its own
          // toJson() explicitly — not `audioList` (raw pre-parse JSON, wrong
          // shape for the disk-fallback read below) and not `audios` directly
          // (bare jsonEncode cannot serialize AudioModel).
          await PersistentCacheService().set(
            CacheKeys.audios,
            {'items': audios.map((a) => a.toJson()).toList()},
            ttl: const Duration(days: 365),
          );

          return audios;
        }
      }
      
      debugPrint('[AudioRepository] No audios found or invalid response');
      return [];
    } catch (e) {
      debugPrint('[AudioRepository] Error fetching audios: $e — trying disk fallback');
      final disk = await PersistentCacheService().get(CacheKeys.audios);
      if (disk != null && disk['items'] is List) {
        final items = (disk['items'] as List)
            .map((j) => AudioModel.fromJson(j as Map<String, dynamic>))
            .toList();
        debugPrint('[AudioRepository] Disk fallback: ${items.length} audios');
        return items;
      }
      return [];
    }
  }

  // Fetch audios by category (PUBLIC - no auth required)
  Future<List<AudioModel>> fetchAudiosByCategory(String category) async {
    try {
      debugPrint('[AudioRepository] Fetching audios for category: $category');
      final response = await _dio.get('/api/audios/category/$category');
      
      if (response.data['success'] == true && response.data['data'] != null) {
        final List<dynamic> audioList = response.data['data'] as List<dynamic>;
        debugPrint('[AudioRepository] Found ${audioList.length} audios in category $category');
        return audioList.map((json) => AudioModel.fromJson(json)).toList();
      }
      
      return [];
    } catch (e) {
      debugPrint('[AudioRepository] Error fetching audios by category: $e');
      return [];
    }
  }

  // Fetch meditation music
  Future<List<AudioModel>> fetchMeditationMusic() async {
    return fetchAudiosByCategory('meditation');
  }

  // Fetch bhajans
  Future<List<AudioModel>> fetchBhajans() async {
    return fetchAudiosByCategory('bhajan');
  }

  // Fetch chants
  Future<List<AudioModel>> fetchChants() async {
    return fetchAudiosByCategory('chant');
  }

  // Fetch single audio by ID (PUBLIC - no auth required)
  Future<AudioModel?> fetchAudioById(int id) async {
    try {
      final response = await _dio.get('/api/audios/$id');
      
      if (response.data['success'] == true && response.data['data'] != null) {
        return AudioModel.fromJson(response.data['data']);
      }
      
      return null;
    } catch (e) {
      debugPrint('[AudioRepository] Error fetching audio by ID: $e');
      return null;
    }
  }

  // Search audios (PUBLIC - no auth required)
  Future<List<AudioModel>> searchAudios(String query) async {
    try {
      final response = await _dio.get(
        '/api/audios/search',
        queryParameters: {'q': query},
      );
      
      if (response.data['success'] == true && response.data['data'] != null) {
        final List<dynamic> audioList = response.data['data'] as List<dynamic>;
        return audioList.map((json) => AudioModel.fromJson(json)).toList();
      }
      
      return [];
    } catch (e) {
      debugPrint('[AudioRepository] Error searching audios: $e');
      return [];
    }
  }

  // Fetch audios by language (PUBLIC - no auth required)
  Future<List<AudioModel>> fetchAudiosByLanguage(String language) async {
    try {
      final response = await _dio.get('/api/audios/language/$language');
      
      if (response.data['success'] == true && response.data['data'] != null) {
        final List<dynamic> audioList = response.data['data'] as List<dynamic>;
        return audioList.map((json) => AudioModel.fromJson(json)).toList();
      }
      
      return [];
    } catch (e) {
      debugPrint('[AudioRepository] Error fetching audios by language: $e');
      return [];
    }
  }

  // Increment play count (PUBLIC - no auth required)
  Future<void> incrementPlayCount(int audioId) async {
    try {
      await _dio.post('/api/audios/$audioId/play');
    } catch (e) {
      debugPrint('[AudioRepository] Error incrementing play count: $e');
    }
  }

  // Fetch popular audios (PUBLIC - no auth required)
  Future<List<AudioModel>> fetchPopularAudios({int limit = 10}) async {
    try {
      final response = await _dio.get(
        '/api/audios/popular',
        queryParameters: {'limit': limit.toString()},
      );
      
      if (response.data['success'] == true && response.data['data'] != null) {
        final List<dynamic> audioList = response.data['data'] as List<dynamic>;
        return audioList.map((json) => AudioModel.fromJson(json)).toList();
      }
      
      return [];
    } catch (e) {
      debugPrint('[AudioRepository] Error fetching popular audios: $e');
      return [];
    }
  }
}
