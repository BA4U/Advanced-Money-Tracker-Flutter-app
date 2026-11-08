# Stripe Proguard rules
-keep class com.stripe.android.** { *; }
-dontwarn com.stripe.android.**

# Razorpay Proguard rules
-keep class com.razorpay.** { *; }
-dontwarn com.razorpay.**

# Kotlin metadata issues
-keep class kotlin.Metadata { *; }

# Firebase
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
-keepattributes Signature
-keepattributes *Annotation*

# Google Sign-In
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**

# Flutter engine
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**

# Google Play Services & Play Core
-keep class com.google.android.gms.common.** { *; }
-keep class com.google.android.play.core.review.** { *; }
-dontwarn com.google.android.play.core.review.**
-keep class com.google.android.play.core.appupdate.** { *; }
-dontwarn com.google.android.play.core.appupdate.**
-keep class com.google.android.play.core.install.** { *; }
-dontwarn com.google.android.play.core.install.**

# Keep enums
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

# Keep Parcelable
-keepclassmembers class * implements android.os.Parcelable {
    public static final android.os.Parcelable$Creator CREATOR;
}

# Keep Serializable
-keepclassmembers class * implements java.io.Serializable {
    static final long serialVersionUID;
    private static final java.io.ObjectStreamField[] serialPersistentFields;
    !static !transient <fields>;
    private void writeObject(java.io.ObjectOutputStream);
    private void readObject(java.io.ObjectInputStream);
    java.lang.Object writeReplace();
    java.lang.Object readResolve();
}
