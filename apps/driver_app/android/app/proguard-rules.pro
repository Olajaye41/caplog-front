# Keep Flutter's generated classes and annotations.
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugin.common.** { *; }
-keep class io.flutter.plugin.platform.** { *; }
-keep class io.flutter.plugin.editing.** { *; }

# Keep Kotlin metadata for reflection used by some libraries.
-keep class kotlin.Metadata { *; }

# Flutter Deferred Components / Play Core fixes for SDK 34+
# These classes are referenced by the Flutter engine but are often missing
# or relocated when using modular Play libraries.
-dontwarn com.google.android.play.core.**
-keep class com.google.android.play.core.** { *; }
-dontwarn com.google.android.play.core.tasks.**
