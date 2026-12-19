# Reglas ProGuard / R8 para Control Asistencia (IIAP)
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# Flutter & Embedding
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.embedding.** { *; }
-dontwarn io.flutter.embedding.**

# Actividad principal y plugins nativos
-keep class pe.gob.iiap.attendance.** { *; }
-keep class com.example.control_asistencia.** { *; }

# Google Sign-In / Play Services
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**

# Mobile Scanner / MLKit / CameraX
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
-keep class androidx.camera.** { *; }

# Flutter Local Notifications / Gson / Serialization
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}
