# Release Notes - Advanced Money Tracker v3.1.6+6

## 🚀 What's New in this Version

### 🛡️ Security & Backend Hardening
*   **Encrypted Payments:** Migrated Razorpay order creation to secure **Firebase Callable Functions**. Your payment keys are now protected by Google Secret Manager.
*   **Anti-Tampering:** Razorpay receipt IDs optimized for strict 40-character limits to prevent order creation failures.
*   **Authenticated API:** All premium upgrade requests now require a verified Firebase identity token.

### 🎨 Premium UI/UX Overhaul
*   **Luminous Splash:** Redesigned the startup sequence with a 1600ms animated logo and a smooth "Fade-to-Black" transition.
*   **Unified Branding:** The high-resolution square logo and premium radial gradients are now consistent across Splash, Welcome, Login, and Signup screens.
*   **Refined Welcome Screen:** Added a professional onboarding experience featuring the golden philosophy: *"You can't manage what you can't see."*
*   **Logo Consistency:** Strictly applied the horizontal brand mark to the app sidebar/drawer for a cleaner look.

### 👤 Authentication Improvements
*   **Social Sign-Up:** Integrated **Google Sign-Up** directly on the registration page for faster onboarding.
*   **Silent Auth:** Refined Google Sign-In logic to handle cancellations gracefully without showing error popups.

### 📦 Technical Optimizations
*   **Play Store Icons:** Re-generated all Android Adaptive Icons with safe-zone padding and white backgrounds to prevent cropping on the Play Store.
*   **Localization Sync:** Verified "Advanced Money Tracker" branding across all 6 supported languages.
