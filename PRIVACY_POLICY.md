# Privacy Policy

**Last updated:** June 28, 2026

This Privacy Policy describes how Advanced Money Tracker ("we", "our", or "us") collects, uses, and shares your information when you use our mobile application.

---

## INFORMATION WE COLLECT

### 1. Account Information
When you create an account, we collect your name, email address, and profile photo (if you choose to provide one).

### 2. Financial Data
We collect and store the financial data you enter into the app, including:
- Transaction records (amounts, categories, descriptions, dates)
- Savings goals and progress
- Loan records (given/received)
- Recurring transaction settings
- Budget preferences

This data is used solely to provide the app's core functionality.

### 3. Device Information
We automatically collect:
- Device model and operating system version
- App version and usage statistics
- Crash reports and performance data (via Firebase Crashlytics & Performance)
- Push notification tokens

### 4. Authentication Data
If you use Google Sign-In, we receive your Google profile information (name, email, profile picture).

---

## HOW WE USE YOUR INFORMATION

We use your information to:
- Provide, maintain, and improve the app's features
- Process and display your financial transactions
- Generate reports, charts, and insights
- Provide AI-powered financial coaching (via Google Gemini API)
- Send notifications about budgets, reminders, and workspace activity
- Analyze app usage to improve user experience
- Detect and prevent fraud or abuse
- Communicate with you about service updates or support requests

---

## AI & DATA PROCESSING

- AI features (AI Coach, transaction parsing, daily insights, receipt OCR) are powered by **Google Gemini API**
- Transaction data sent to Gemini is used **only** to generate real-time responses
- We do **NOT** train AI models on your personal financial data
- AI interactions are stored in your chat history for continuity
- You can disable all AI features at any time in **Settings → Smart Advisor**
- Free tier: 5 AI interactions/day | Premium: 20/day | Pro: unlimited (custom API key)

---

## DATA STORAGE & SECURITY

- **Primary Database:** Firebase Cloud Firestore (Google Cloud Platform, multi-region)
- **File Storage:** Firebase Cloud Storage (for profile photos, receipt images)
- **Local Cache:** Hive (encrypted local storage for offline access)
- **Encrypted Storage:** Flutter Secure Storage (for API keys)

Security measures:
- All data encrypted **in transit** (TLS 1.3)
- Data encrypted **at rest** (AES-256)
- Passwords are never stored locally — authentication is handled by **Firebase Auth**
- API keys stored in encrypted device storage
- Firebase Security Rules restrict data access to authorized users only

---

## DATA SHARING

**We do NOT sell your personal data.**

We may share data in these limited circumstances:
- **With your explicit consent** (e.g., workspace team members see shared transactions)
- **To comply with legal obligations** (court orders, regulatory requests)
- **With service providers** who process data on our behalf under strict data processing agreements:
  - **Firebase (Google)** — Authentication, database, analytics, crash reporting, push notifications, performance monitoring
  - **Google Gemini AI** — AI-powered financial coaching and insights
  - **Razorpay** — Payment processing for premium subscriptions
  - **EmailJS** — Email delivery for workspace invitations

---

## YOUR RIGHTS & CONTROLS

You have full control over your data:

| Right | How to exercise |
|-------|----------------|
| **Access** | View all your data in the app (Transactions, Goals, Loans, Reports) |
| **Export** | Export transactions as PDF, CSV, or Excel from Reports or Transactions |
| **Update** | Edit profile, transactions, and settings at any time |
| **Delete Account** | Settings → Delete Account (permanently removes all your data) |
| **Disable AI** | Settings → Smart Advisor toggle |
| **Opt out of notifications** | Settings → Budget Alerts toggle, or device notification settings |

### Data Retention
We retain your data until you delete your account. When you delete your account:
- All transactions, goals, loans, and settings are permanently deleted
- Chat history with AI Coach is deleted
- Profile information is removed
- Backups are purged within 30 days

---

## THIRD-PARTY SERVICES

### Firebase (Google LLC)
- **Purpose:** Authentication, database, storage, analytics, crash reporting, push notifications, performance monitoring
- **Privacy Policy:** https://policies.google.com/privacy
- **Data processed:** Account info, transaction data, device info, crash logs

### Google Gemini AI
- **Purpose:** AI-powered financial coaching, transaction parsing, insights
- **Privacy Policy:** https://policies.google.com/privacy
- **Data processed:** Transaction descriptions, user queries to AI Coach

### Razorpay
- **Purpose:** Payment processing for premium subscriptions
- **Privacy Policy:** https://razorpay.com/privacy
- **Data processed:** Payment amount, email (for receipt), transaction ID

### EmailJS
- **Purpose:** Email delivery for workspace invitations
- **Privacy Policy:** https://www.emailjs.com/legal/privacy-policy/
- **Data processed:** Inviter and invitee email addresses

---

## CHILDREN'S PRIVACY

This app is not intended for children under **13 years of age**. We do not knowingly collect personal information from children under 13. If we discover that a child under 13 has provided us with personal data, we will delete it immediately. If you believe a child under 13 has provided us with data, please contact us at **support@moneytracker.app**.

---

## CHANGES TO THIS POLICY

We may update this Privacy Policy from time to time. Changes will be notified via:
- In-app notification
- Email (if you have provided one)
- Updated "Last updated" date at the top

We encourage you to review this policy periodically.

---

## CONTACT US

If you have questions, concerns, or requests regarding this Privacy Policy:

| Method | Details |
|--------|---------|
| **Email** | support@moneytracker.app |
| **Website** | https://advancedmoneytracker.com |
| **Address** | *(your company address, if applicable)* |

---

## COMPLIANCE

- **GDPR (Europe):** We comply with GDPR requirements — you have the right to access, rectify, port, and erase your data
- **CCPA (California):** We comply with CCPA — we do not sell personal information
- **DPDP Act (India):** We comply with India's Digital Personal Data Protection Act
