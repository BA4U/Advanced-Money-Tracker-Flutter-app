# Technical Stack Recommendations - Advanced Money Tracker Website

## Recommended Stack for High-Aesthetics
*   **Framework:** Next.js (App Router) for SEO and performance.
*   **Styling:** Tailwind CSS + Framer Motion (for the premium micro-interactions).
*   **Icons:** Lucide React (Clean, modern outlines).
*   **Deployment:** Vercel or Firebase Hosting.
*   **Components Library:** Shadcn UI (Customized with the brand's Glassmorphism tokens).

## Key Implementation Tips for the AI
1.  **Glassmorphism:** Use `backdrop-filter: blur(12px)` and semi-transparent backgrounds for all cards.
2.  **Animations:** Use Framer Motion `initial={{ opacity: 0, y: 20 }} whileInView={{ opacity: 1, y: 0 }}` for section entries.
3.  **Gold Gradient:** Define a custom Tailwind utility for the gold gradient: `bg-gradient-to-r from-[#FFD700] to-[#FFA500]`.
4.  **Dark Mode:** The site should be hard-coded to Dark Mode as it represents the "Premium" brand.
5.  **SEO:** Ensure Meta tags are set correctly (Title: "Advanced Money Tracker | Clarity for your Capital").
