# ASO Experimentation & Dual Store Listing Strategy

> **Core Objective:** Test `Advanced Money Tracker: Budget` (Brand-First) vs `Smart Money Tracker & Budget` (Keyword-First)  
> **Launch Window:** November 2026  
> **Target Lift:** Boost Store Page Conversion Rate from **8.97% → 25%+**  
> **Tool:** Google Play Console → *Store presence* → *Store listing experiments*  

---

## 1. Dual Listing A/B Test Architecture

Google Play allows running side-by-side experiments where incoming search traffic is dynamically split 50/50 without breaking existing user installs.

```
                                  100% Incoming Play Store Visitors
                                                 │
                                 ┌───────────────┴───────────────┐
                                 ▼ (50%)                         ▼ (50%)
                     ┌───────────────────────┐       ┌───────────────────────┐
                     │       Variant A       │       │       Variant B       │
                     │     (Brand-First)     │       │    (Keyword-First)    │
                     ├───────────────────────┤       ├───────────────────────┤
                     │ Advanced Money Tracker│       │ Smart Money Tracker   │
                     │       : Budget        │       │       & Budget        │
                     │                       │       │                       │
                     │ Baseline Screenshots  │       │ Variant B Screenshots │
                     │ (AMT Framed set)      │       │ (2s Speed, Privacy)   │
                     └───────────┬───────────┘       └───────────┬───────────┘
                                 │                               │
                                 └───────────────┬───────────────┘
                                                 ▼
                                     Statistical Significance
                                       (+15% to +40% Install Lift)
```

---

## 2. Side-by-Side Variant Comparison

| Attribute | Variant A (Brand Baseline) | Variant B (High-Converting Challenger) |
| :--- | :--- | :--- |
| **App Title (30 chars)** | `Advanced Money Tracker: Budget` | `Smart Money Tracker & Budget` |
| **Brand Alignment** | 100% matches `advancedmoneytracker.com` and video narration. | Targets users searching for simplified "smart" budgeting. |
| **Short Description (80 chars)**| `Smart budget tracker, expense manager & financial planner to grow your savings.` | `Effortless expense tracker with AI financial coach, offline sync & smart budgets` |
| **Screenshot 1** | Dashboard Balance Overview | **"Smart Money Tracker"** *(100% Private • Works Offline)* |
| **Screenshot 2** | Income & Expense list | **"Log Expenses in 2 Seconds"** *(Quick voice/keypad)* |
| **Screenshot 3** | Savings Goal Bar | **"Reach Your Savings Goals Faster"** |
| **Screenshot 4** | Add Members Sheet | **"Share Budgets with Family"** |
| **Screenshot 5** | AI Chat Screen | **"Your Personal AI Financial Coach"** *(Gemini)* |
| **Screenshot 6** | Monthly Analytics Chart | **"Visualize Spending & Export PDF"** |
| **Screenshot 7** | Recurring List | **"Never Miss Bills or Subscriptions"** |
| **Asset Location** | `Playstore_Framed_Screenshots/` | `Variant_B_High_Converting_Screenshots/` |

---

## 3. Step-by-Step Play Console Execution Guide

1. **Log in to Google Play Console** → Select `Advanced Money Tracker: Budget`.
2. Under the left menu, open **Grow** → **Store presence** → **Store listing experiments**.
3. Click **Create experiment**:
   * **Experiment name:** `EXP-01-TITLE-AND-BENEFIT-SCREENSHOTS`
   * **Store listing:** `Default store listing`
   * **Traffic proportion:** `50%`
4. **Configure Variant B:**
   * Under **App details**, check **Add custom title** and enter:  
     `Smart Money Tracker & Budget`
   * Under **Short description**, enter:  
     `Effortless expense tracker with AI financial coach, offline sync & smart budgets`
   * Under **Phone screenshots**, upload the 8 files from:  
     `AMT_Product_Launch_Kit/02_App_Screenshots_Organized/Variant_B_High_Converting_Screenshots/`
5. Click **Save** and **Start experiment**.
6. **Timeline:** Run for 14 days until Google displays statistical significance. Apply the winner with one click.
