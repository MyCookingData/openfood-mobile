# Flutter Stripe required rules
-dontwarn com.stripe.android.pushProvisioning.**
-dontwarn kotlinx.parcelize.**
-keep class com.stripe.** { *; }
-keep class com.flutter.stripe.** { *; }
-keep class com.reactnativestripesdk.** { *; }

# Flutter Local Notifications & Gson
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.google.gson.** { *; }

# Keep MainActivity and app classes
-keep class openfood.app.** { *; }
