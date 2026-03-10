# Advanced Money Tracker - Brand Guidelines

This document serves as the official design system for the **Advanced Money Tracker (AMT)**. All new components and page edits MUST adhere to these specifications to maintain a premium, cohesive, and state-of-the-art aesthetic.

## 1. Core Visual Strategy
- **Style**: Premium Minimalist with subtle Glassmorphism.
- **Tone**: Professional, clear, and high-end ("Wealth Management" feel).
- **Key Mechanic**: High contrast between deep backgrounds and vibrant functional colors (Azure, Emerald, Red).

---

## 2. Color System

### A. Theme Colors
| Token | Value | Role |
| :--- | :--- | :--- |
| `Primary` | `#00A3FF` | Azure Blue - Core brand identity, highlights, active states. |
| `Surface` | `#111827` | Bunker - Card backgrounds, secondary layers. |
| `Deep BG` | `#0B0F19` | Main application background. |
| `Glass` | `rgba(17, 24, 39, 0.7)` | Translucent layers with `blur(12px)`. |

### B. Functional Colors
- **Income/Success**: `#10B981` (Emerald)
- **Expense/Danger**: `#EF4444` (Red)
- **Muted Text**: `#9CA3AF` (Gray-400)
- **Main Text**: `#F9FAFB` (Alabaster)

---

## 3. Spacing & Grid System

Precision in spacing is what makes the UI feel "Premium".

| Token | Desktop (Ref) | Mobile (Ref) | Usage |
| :--- | :--- | :--- | :--- |
| `XS` | 8px | 8px | Micro-gaps (icons, labels) |
| `SM` | 14px | 12px | Small internal padding |
| `MD` | 20px | 16px | Standard component padding |
| `LG` | 32px | 24px | Page margins, large card padding |
| `XL` | 56px | 40px | Hero sections, section headers |

---

## 4. Typography Standards

| Element | Weight | Size (Range) | Letter Spacing |
| :--- | :--- | :--- | :--- |
| **H1** | 300 (Light) | 2.5rem - 1.75rem | -0.03em |
| **H2/H3** | 700 (Bold) | 1.5rem - 1.25rem | -0.02em |
| **Body** | 400 (Regular) | 0.95rem - 0.875rem | Normal |
| **Labels** | 800 (Extra) | 0.65rem - 0.75rem | 0.06em (Caps) |

---

## 5. Component Patterns

### A. Premium Cards
The "AMT Card" is the building block of the UI.
- **Rounded Corners**: Always use `var(--radius-lg)` (**24px**) for top-level cards. Nested elements use `12px` or `16px`.
- **Interactions**: On hover, lift up by `-2px` or `-4px` with a subtle increase in background opacity (`0.04` -> `0.07`).
- **Pill View (Compact)**: For lists (like Transactions), use `padding: 12px 16px` with `border-radius: 12px`.
- **Android Phone Fix**: Reduce internal padding to `12px` (`0.75rem`) to ensure content doesn't wrap unnecessarily on small screens.

### B. Pills & Badges
Designed to be high-impact but low-space (Maximum Overview).
- **Dimensions**: `padding: 2px 10px`.
- **Style**: `border-radius: 999px` (Full Pill).
- **Background**: `rgba(255, 255, 255, 0.05)` base with a `1px` border using the categorical color (e.g., Azure for "Personal", Emerald for "Investment").
- **Font**: 0.65rem, All-Caps, 800 Weight.
- **Goal**: Never let a pill take up more than 20% of the available horizontal space in a list item.

### C. Buttons
- **Primary (CTA)**: Use the **Gold Gradient** (`#FFD700` to `#D4AF37`) with dark text (`#000`) for the "Premier" feel.
- **Secondary**: Transparent with `1px` white border (20% opacity).
- **Radius**: Large buttons use `Full (9999px)`. Input-linked buttons use `12px`.

---

## 6. Layout Logic (Mobile vs Desktop)

### Desktop Overview
- Sidebar width: `280px`.
- Content padding: `LG (32px)`.
- Cards: Grid display, multi-column.

### Mobile Overview
- Bottom bar navigation.
- Content padding: `MD (16px)`.
- Cards: Single column, full width.
- **Input Modals**: Use the "Drawer" pattern (Slide up from bottom, `100%` width, `20px` top corner radius).

---

## 7. Golden Rules
1. **Never use plain white/black**: Use the Surface (#111827) and Muted Text (#9CA3AF) tokens.
2. **Glass is better**: Use `backdrop-filter: blur(12px)` for dropdowns and overlays.
3. **Smooth Transitions**: All interactive elements MUST have `transition: all 0.2s cubic-bezier(0.16, 1, 0.3, 1)`.
