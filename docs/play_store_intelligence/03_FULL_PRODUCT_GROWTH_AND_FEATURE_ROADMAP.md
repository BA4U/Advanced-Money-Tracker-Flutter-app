# Full Product Growth & Feature Roadmap

> **Time Horizon:** Q4 2026 – Q1 2027  
> **Goal:** Transform Advanced Money Tracker into a high-retention, viral personal finance ecosystem across Android and Web.

---

## 1. Mobile App Improvements (Flutter)

### A. Frictionless Onboarding ("Guest Mode")
* **Current Friction:** Users are prompted to sign in before experiencing value.
* **Solution:** Allow first-time users to immediately log an expense or view the demo dashboard without signing in. Store data in local Hive storage.
* **Conversion Impact:** Reduces first-launch drop-off by **30–45%**. Once the user has logged 3 expenses, prompt: *"Create a free account to back up your data and sync with web."*

### B. SMS Transaction Auto-Detection (India Specific)
* **Status in Repo:** `sms_detection/` module is already stubbed out.
* **Why It Matters:** In India, 90% of financial transactions generate transactional SMS (UPI, HDFC, SBI, ICICI, Axis). Apps like Walnut, Fold, and Axio grew to millions of users primarily because users never have to type expenses manually.
* **Action:** Finalize the local on-device regex SMS parser for bank debits and UPI alerts. Emphasize: *"Processed 100% on your device — SMS never leaves your phone."*

### C. Home Screen Quick-Action Widgets
* Provide Android home screen widgets:
  1. **Quick-Add Widget (1×1):** One tap opens the expense input keypad.
  2. **Net Balance Widget (2×2):** Displays live monthly balance and today's spend.
* **Retention Impact:** Drastically increases daily active usage (DAU).

### D. Built-in In-App Review Prompt
* Trigger Google Play's In-App Review API (`in_app_review` package) after the user reaches a milestone (e.g. logging 5 transactions or achieving 50% of a savings goal).
* Moving from 0 reviews to **4.5★ with 50+ reviews** directly unlocks Google Play Explore algorithm recommendations.

---

## 2. Web App Improvements (React / Vite)

Your web application lives in `frontend/`. It is a powerful companion to the mobile app, but currently operates in isolation.

### A. Dedicated High-Converting Landing Page
* Currently, visitors to the web URL immediately hit the login/dashboard screen.
* **Solution:** Create an aesthetic public landing page (`/` or `about`) featuring:
  * Prominent **"Get it on Google Play"** badge linking directly to your store URL.
  * Interactive live preview or 15-second feature video from `AMT_Product_Launch_Kit`.
  * Feature highlight: *"Syncs effortlessly between Web and Android"*.
* **SEO Boost:** Target high-volume search queries: *"Free money tracker India"*, *"AI budget manager web"*, *"offline expense tracker app"*.

### B. Bi-Directional Web ↔ Mobile QR Code Handoff
* When a user visits the web app, provide a prominent *"Download Android App"* button with a scannable QR code.
* When mobile users need deep exports, allow 1-click QR code web login to view large charts on desktop.

---

## 3. Viral Loops & Referral Growth

### A. "Family / Roommate Expense Split" Invites
* Users who create a Shared Workspace can share a dynamic deep link (`advancedmoneytracker.com/join?code=XYZ`).
* When the recipient taps the link:
  * If installed: Opens workspace directly.
  * If not installed: Redirects to Google Play Store, and upon first open, automatically attaches them to the workspace.
* **Growth Multiplier:** Every 1 user invites 2–3 active family members or roommates.

---

## 4. Quarterly Execution Timeline

| Milestone | Target Completion | Key Deliverables |
| :--- | :--- | :--- |
| **Phase 1: Release & ASO Fix** | Nov 28, 2026 | Submit 4 drafted console changes; launch Store Listing Experiment #1; activate GitHub Actions CI/CD. |
| **Phase 2: Review & Trust Boost** | Dec 10, 2026 | Implement In-App Review prompt in Flutter; update privacy badges; launch guest mode onboarding. |
| **Phase 3: Web Landing Page & SEO**| Dec 25, 2026 | Deploy landing page with Play Store badges, feature showcase, and SEO Schema.org structured data. |
| **Phase 4: Smart Automation** | Jan 15, 2027 | Ship on-device SMS parsing; launch home screen widgets; activate workspace deep-link invitations. |
