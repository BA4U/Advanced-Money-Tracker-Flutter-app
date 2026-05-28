# Stripe Proguard rules
-keep class com.stripe.android.** { *; }
-dontwarn com.stripe.android.**

# Kotlin metadata issues
-keep class kotlin.Metadata { *; }
