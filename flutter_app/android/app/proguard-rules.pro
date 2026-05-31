# Stripe Proguard rules
-keep class com.stripe.android.** { *; }
-dontwarn com.stripe.android.**

# Razorpay Proguard rules
-keep class com.razorpay.** { *; }
-dontwarn com.razorpay.**

# Kotlin metadata issues
-keep class kotlin.Metadata { *; }
