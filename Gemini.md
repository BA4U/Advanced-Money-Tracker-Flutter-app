# Advanced Money Tracker - System Instructions

## 1. High-Level Prompt
**Objective:** Build a premium, modern, AI-powered personal finance application called "Advanced Money Tracker".
**Target Audience:** Users seeking a sophisticated, distraction-free tool to manage wealth and receive intelligent insights without a subscription.
**Core Value:** Aesthetic clarity combined with AI-driven financial coaching.

## 2. User Roles & Permissions
*   **Standard User:** Can register/login, manage their own data, and access all free features including AI insights.

## 3. Core Features (Functional Requirements)
*   **User Authentication:** Firebase Authentication (Email/Password, Google Sign-In).
*   **Transaction Management:** 
    *   Add Income/Expense with Amount, Category, Date, Note.
    *   Edit/Delete transactions.
*   **Category Management:** Create, edit, and color-code custom categories (e.g., Food, Rent, Salary).
*   **Budgeting:** Set monthly limits per category and track progress (visual progress bars).
*   **Reporting:** Monthly summary dashboard with pie charts (expense breakdown) and line graphs (spending trends).
*   **AI Financial Coach:** 
    *   A dedicated "Ask AI" section.
    *   Analyzes transaction data to provide personalized feedback (e.g., "You spent 20% more on dining out this month").
    *   *Note:* Use a modular service for AI to allow easy integration of local LLMs or OpenAI.
*   **Data Persistence:** Firebase Cloud Firestore (NoSQL Real-time Database).
*   **Hosting:** Firebase Hosting.
*   **Cross-Platform UI:** Mobile-First design (PWA) that scales up gracefully to Desktop.

## 4. Navigation Structure
*   **Mobile (Bottom Bar):** Dashboard, Transactions, Add (+), Budget, Profile.
*   **Desktop (Sidebar):** Dashboard, Transactions, Budget, Reports, AI Coach, Settings.

## 5. Detailed Page Specifications

### A. Dashboard (Home)
*   **Header:** Welcome message + "Total Balance" display (prominent).
*   **Cards:**
    *   *Quick Stats:* Income vs Expense this month.
    *   *Recent Activity:* List of last 5 transactions.
    *   *Budget Health:* Single bar showing Total Spent vs Total Budget.
*   **AI Insight Snippet:** A small card showing the latest tip from the AI Coach.

### B. Transactions
*   **Filter:** Month/Year selector, Type (Income/Expense).
*   **List:** Clean list of transactions with icons for categories.
*   **Add/Edit Modal:** Form to input transaction details.

### C. Budget
*   **View:** List of categories with progress bars.
*   **Logic:** Green bar = safe, Yellow = nearing limit, Red = over budget.

### D. AI Coach
*   **Chat Interface:** Chat-like UI to ask questions about finances.
*   **Insights Feed:** Auto-generated monthly insights.

## 6. Data & Logic Rules
*   **Validation:** Amounts must be positive. Date cannot be in the future (optional).
*   **Privacy:** AI analysis should be done securely.
