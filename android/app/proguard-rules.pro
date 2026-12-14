# ─────────────────────────────────────────────────────────────────────────────
# Flutter
# ─────────────────────────────────────────────────────────────────────────────
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.**

# ─────────────────────────────────────────────────────────────────────────────
# Google Sign-In (google_sign_in_android 7.x — uses Credential Manager)
# These classes are loaded reflectively and MUST NOT be stripped.
# ─────────────────────────────────────────────────────────────────────────────

# The plugin itself
-keep class io.flutter.plugins.googlesignin.** { *; }

# AndroidX Credential Manager — core
-keep class androidx.credentials.** { *; }
-keep interface androidx.credentials.** { *; }
-dontwarn androidx.credentials.**

# AndroidX Credential Manager — exceptions
-keep class androidx.credentials.exceptions.** { *; }
-dontwarn androidx.credentials.exceptions.**

# Google Identity library (googleid) — provides GoogleIdTokenCredential
-keep class com.google.android.libraries.identity.googleid.** { *; }
-dontwarn com.google.android.libraries.identity.googleid.**

# Google Identity Services — authorization
-keep class com.google.android.gms.auth.api.identity.** { *; }
-dontwarn com.google.android.gms.auth.api.identity.**

# Google Play Services — common
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**

# Keep Android resource lookup for default_web_client_id
# (used by google_sign_in_android to read serverClientId from google-services.json)
-keepclassmembers class **.R$string {
    public static final int default_web_client_id;
}

# ─────────────────────────────────────────────────────────────────────────────
# Firebase
# ─────────────────────────────────────────────────────────────────────────────
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**

# ─────────────────────────────────────────────────────────────────────────────
# OneSignal
# ─────────────────────────────────────────────────────────────────────────────
-keep class com.onesignal.** { *; }
-dontwarn com.onesignal.**

# ─────────────────────────────────────────────────────────────────────────────
# CometChat
# ─────────────────────────────────────────────────────────────────────────────
-keep class com.cometchat.** { *; }
-dontwarn com.cometchat.**
-keep class org.greenrobot.eventbus.** { *; }
-dontwarn org.greenrobot.eventbus.**

# ─────────────────────────────────────────────────────────────────────────────
# WebView (for video players and HLS streaming)
# ─────────────────────────────────────────────────────────────────────────────
-keepclassmembers class * extends android.webkit.WebViewClient {
    public void *(android.webkit.WebView, java.lang.String, android.graphics.Bitmap);
    public boolean *(android.webkit.WebView, java.lang.String);
}

# Keep WebView JavaScript Interface classes
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# Keep WebView classes for HLS video streaming
-keep class android.webkit.WebView { *; }
-keep class android.webkit.WebViewClient { *; }
-keep class android.webkit.WebChromeClient { *; }
-keep class android.webkit.WebSettings { *; }
-keep class android.webkit.JavascriptInterface { *; }

# Keep WebView SSL error handling
-keep class android.webkit.SslErrorHandler { *; }
-keep class android.net.http.SslError { *; }

# Keep WebView resource classes
-keep class android.webkit.WebResourceRequest { *; }
-keep class android.webkit.WebResourceResponse { *; }
-keep class android.webkit.WebResourceError { *; }

# ─────────────────────────────────────────────────────────────────────────────
# flutter_local_notifications + Gson
# The plugin persists scheduled notifications as JSON and reads them back with
# an anonymous `new TypeToken<ArrayList<NotificationDetails>>() {}`. Without
# these rules R8 drops that subclass's generic signature and the
# BOOT_COMPLETED / MY_PACKAGE_REPLACED receiver throws
# "TypeToken must be created with a type argument", killing the app process on
# the first launch after a reboot or an update. Rules per the plugin README,
# which defers to the Gson project's own ProGuard example.
# ─────────────────────────────────────────────────────────────────────────────

# Retain generic signatures of TypeToken and its subclasses (R8 3.0+).
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken

# Keep adapter interfaces so @JsonAdapter / RuntimeTypeAdapterFactory still resolve.
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer

# Stop R8 leaving @SerializedName-mapped fields permanently null.
-keepclassmembers,allowobfuscation class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

-dontwarn sun.misc.**

# The models Gson reflects over. Their field names are the on-disk JSON keys,
# so obfuscating them would break notifications persisted by an earlier build.
-keep class com.dexterous.flutterlocalnotifications.models.** { *; }

# ─────────────────────────────────────────────────────────────────────────────
# App entry points
# ─────────────────────────────────────────────────────────────────────────────
-keep class com.spiritual.app.** { *; }
-keep class com.spiritual.app.MainActivity { *; }

# ─────────────────────────────────────────────────────────────────────────────
# Kotlin
# ─────────────────────────────────────────────────────────────────────────────
-keep class kotlin.** { *; }
-keep class kotlinx.** { *; }
-dontwarn kotlin.**

# ─────────────────────────────────────────────────────────────────────────────
# Reflection / annotations (required by many libraries)
# ─────────────────────────────────────────────────────────────────────────────
-keepattributes *Annotation*
-keepattributes Signature
-keepattributes SourceFile,LineNumberTable
-keepattributes InnerClasses
-keepattributes EnclosingMethod
