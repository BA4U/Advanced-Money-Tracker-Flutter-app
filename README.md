<p align="center">
  <img src="AMT_Product_Launch_Kit/01_Branding_and_Identity/AMT_horizontal_transparent_Logo_hd.png" alt="Advanced Money Tracker Logo" width="420" />
</p>

<h3 align="center">
  Take control of your money, build lasting habits, and reach your financial goals — effortlessly.
</h3>

<p align="center">
  <a href="https://play.google.com/store/apps/details?id=com.advancedmoneytracker.advanced_money_tracker">
    <img src="https://img.shields.io/badge/Google%20Play-Download%20App-00C853?style=for-the-badge&logo=google-play&logoColor=white" alt="Get it on Google Play" />
  </a>
  <a href="https://advanced-money-tracker.web.app">
    <img src="https://img.shields.io/badge/Web%20App-Launch%20Now-0288D1?style=for-the-badge&logo=firebase&logoColor=white" alt="Open Web App" />
  </a>
  <img src="https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Firebase-Node%2024-FFCA28?style=for-the-badge&logo=firebase&logoColor=black" alt="Firebase" />
</p>

<p align="center">
  <img src="AMT_Product_Launch_Kit/01_Branding_and_Identity/feature_graphic.png" alt="Advanced Money Tracker Feature Banner" width="860" />
</p>

---

## Why We Built This

Most people don't struggle with money because they don't care — they struggle because tracking every expense feels tedious, spreadsheets break, and financial advice is either generic or locked behind expensive subscriptions.

**Advanced Money Tracker** was built with a simple goal: **help everyday people, students, families, and roommates save more time, understand where their money goes, and reach their financial goals with clarity.** No clutter, no intrusive ads — just a calm, intelligent companion that turns daily money tracking into a 2-second habit.

---

## Who It Helps & How It Saves You Time

* **Individuals & Students:** Log expenses in 2 seconds by typing or speaking naturally (*"Coffee 150"*, *"Salary received 25000"*), and let AI categorize and summarize your month automatically.
* **Goal Builders:** Set savings targets (emergency fund, travel, debt payoff) with clear progress bars, smart defaults, and coaching on how to get there faster.
* **Families & Roommates:** Create **Shared Workspaces** with role-based permissions (Owner, Admin, Editor, Viewer) to manage household budgets or split expenses transparently.
* **Busy Professionals:** Stay on top of **Scheduled Bills & EMIs**, track **Loans** (money lent or borrowed), and export **PDF / CSV reports** anytime.

---

## Key Features

### 1. AI Financial Coach (Streaming)
Ask real questions about your finances (*"How can I save more this month?"*, *"Analyze my top spending categories"*) and get personalized, actionable feedback grounded in your actual transaction history — served securely through Firebase Cloud Functions (`aiGenerateStream` & `aiGenerate`).

### 2. 2-Second Quick Log & Receipt Scanning
* **Natural Language & Voice Input:** Type or speak a transaction and let AI extract the amount, category, type, and note automatically.
* **Receipt Scanner:** Snap a receipt photo to parse items and totals without manual entry.
* **Smart Auto-Categorization:** Automatically maps entries into Needs, Wants, Investments, Savings, or your custom categories.

### 3. Budgets, Goals, Loans & Scheduled Bills
* **Category Budgets:** Visual health bars (safe, nearing limit, over budget) so you know where you stand at a glance.
* **Savings Goals:** Track target amounts, deadlines, and contributions in one unified card.
* **Loans & EMI Tracker:** Keep a clean record of money you lend or borrow.
* **Recurring Transactions:** Automate reminders for rent, subscriptions, and monthly income.

### 4. Privacy-First & Offline-Ready
* **Works Offline:** Local Hive caching lets you log and browse even on spotty networks, syncing seamlessly when back online.
* **On-Device SMS Auto-Detection (Android):** Optional local parsing of bank/UPI alert SMS — processed 100% on your device.
* **Fresh Start & 1-Tap CSV Backup:** Start a new month clean by archiving/clearing a selected date range while keeping your goals and loans intact.

---

## App Screenshots & Demo

> **Demo Video:** [Watch the mobile walkthrough (MP4)](AMT%20All%20Assets%20SS%20Playstore/Phone%20screenshot%20of%20AMT.mp4)

| Dashboard & Net Balance | Expense Distribution | AI Financial Coach | Transactions Feed |
| :---: | :---: | :---: | :---: |
| <img src="AMT_Product_Launch_Kit/02_App_Screenshots_Organized/HighRes_Device_Screenshots/01_Dashboard_Header_And_Balance.png" width="210" /> | <img src="AMT_Product_Launch_Kit/02_App_Screenshots_Organized/HighRes_Device_Screenshots/02_Dashboard_Expense_Distribution.png" width="210" /> | <img src="AMT%20All%20Assets%20SS%20Playstore/AI%20COACH%20SS.jpeg" width="210" /> | <img src="AMT_Product_Launch_Kit/02_App_Screenshots_Organized/04_Transactions_Feed.jpeg" width="210" /> |

| Savings Goals | Shared Workspaces | Scheduled Bills | Monthly Reports |
| :---: | :---: | :---: | :---: |
| <img src="AMT_Product_Launch_Kit/02_App_Screenshots_Organized/03_Savings_Goals.jpeg" width="210" /> | <img src="AMT_Product_Launch_Kit/02_App_Screenshots_Organized/05_Shared_Workspaces.jpeg" width="210" /> | <img src="AMT_Product_Launch_Kit/02_App_Screenshots_Organized/06_Scheduled_Recurring_Bills.jpeg" width="210" /> | <img src="AMT_Product_Launch_Kit/02_App_Screenshots_Organized/07_Monthly_Reports_and_Analytics.jpeg" width="210" /> |

---

## How It Works (Architecture)

```text
┌───────────────────────────┐       HTTPS / Callable       ┌──────────────────────────────────┐
│  Flutter App (Android/Web)│ ───────────────────────────▶ │ Firebase Cloud Functions (Node 24)│
│  • Riverpod + GoRouter    │                              │  • aiGenerate / aiGenerateStream │
│  • Hive Offline Cache     │ ◀─────────────────────────── │  • Quota & Auth Enforcement      │
│  • Local SMS Parser       │       SSE Token Stream       │  • Secret Manager (GEMINI_API_KEY)│
└─────────────┬─────────────┘                              └─────────────────┬────────────────┘
              │                                                              │
              ▼                                                              ▼
┌───────────────────────────┐                              ┌──────────────────────────────────┐
│  Firebase Auth & Storage  │                              │         Cloud Firestore          │
│  • Google / Email Sign-In │                              │  • Workspaces & RBAC Rules       │
│  • Receipt Uploads        │                              │  • Transactions, Goals, Loans    │
└───────────────────────────┘                              └──────────────────────────────────┘
```

### Repository Structure

| Directory | Description |
| :--- | :--- |
| `flutter_app/` | Cross-platform Flutter mobile & web application (Riverpod, GoRouter, Material 3). |
| `functions/` | Firebase Cloud Functions v2 (Node 24) — AI proxy (`aiGenerate`, `aiGenerateStream`), quota management, RevenueCat webhook, and email invites. |
| `frontend/` | React + Vite web companion app. |
| `firestore.rules` | Role-based Cloud Firestore security rules. |
| `firestore-tests/` | Emulator security rule tests (`security.test.js`, `rules.test.js`). |
| `docs/` | Release playbooks, incident runbooks, and architecture specs. |

---

## Getting Started (Local Development)

### Prerequisites
* **Flutter SDK** (`>= 3.35.0`, Dart `>= 3.10.0`)
* **Java JDK 17** & **Android SDK** (for Android builds)
* **Node.js 24** & **Firebase CLI** (for Cloud Functions)

### Run the Flutter App
```bash
cd flutter_app
flutter pub get
flutter analyze lib
flutter run
```

### Build a Release Bundle
Release signing files (`flutter_app/android/key.properties` and `*.jks`) are intentionally gitignored. See [flutter_app/android/SIGNING.md](flutter_app/android/SIGNING.md) for local signing setup.
```bash
cd flutter_app
flutter build appbundle --release --no-tree-shake-icons
```

### Run Firestore Security Tests
```bash
cd firestore-tests
npm install
npm test
```

---

## Contributing & Support

Contributions, bug reports, and feature ideas are warmly welcome!
* Open an issue or pull request on GitHub.
* Questions or feedback? Reach out at **support@advancedmoneytracker.com**.
* Read our [Privacy Policy](PRIVACY_POLICY.md) and [Changelog](CHANGELOG.md).
