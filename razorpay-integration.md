# Razorpay Integration Plan

## Goal
Set up Razorpay payment gateway to allow users to upgrade to Premium/Pro Max tiers and ensure their account status is updated upon successful payment.

## Tasks
- [ ] **Step 1: Update Dependencies** → Add `razorpay_flutter: ^1.3.7` to `pubspec.yaml` and run `flutter pub get`.
- [ ] **Step 2: Configure Keys** → Add `RAZORPAY_KEY_ID` to `.env` file.
- [ ] **Step 3: Create Payment Service** → Implement `lib/core/services/payment_service.dart` using `razorpay_flutter`.
- [ ] **Step 4: Update Premium Provider** → Add `upgradeUserTier` method and payment handling logic in `premium_provider.dart`.
- [ ] **Step 5: Integrate UI** → Update `PremiumScreen` to initiate payment when "Start Free Trial" or "Upgrade" is clicked.
- [ ] **Step 6: Handle Confirmation** → Implement success/failure listeners and update Firestore `tier` field.

## Done When
- [ ] User can click "Upgrade" and see the Razorpay checkout overlay.
- [ ] Successful payment updates the user's `tier` in Firestore to 'premium' or 'pro'.
- [ ] UI reflects the new tier status immediately after payment.
- [ ] Payment activity is logged in `activity_logs`.
