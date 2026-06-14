/** @type {import('tailwindcss').Config} */
export default {
    content: [
        "./index.html",
        "./src/**/*.{js,ts,jsx,tsx}",
    ],
    theme: {
        extend: {
            colors: {
                // ── Luminous Ledger Brand Palette ──
                brand: {
                    blue: '#1CB4FF',        // Electric Blue — primary actions
                    'blue-dim': '#8bceff',   // primary-fixed-dim
                    dark: '#0a1422',         // Deep Midnight background
                    emerald: '#44dfab',      // Mint Green — income/success
                    rose: '#ffb4ab',         // Soft Red — expense/error
                    gold: '#F2C100',         // Gold — AI insights only
                    text: '#d9e3f7',         // on-surface
                    muted: '#bdc8d2',        // on-surface-variant
                },
                // ── Tonal Surface System ──
                surface: {
                    DEFAULT: '#0a1422',
                    dim: '#0a1422',
                    bright: '#303a49',
                    lowest: '#050e1c',
                    low: '#121c2a',
                    container: '#16202e',
                    high: '#212a39',
                    highest: '#2c3545',
                    variant: '#2c3545',
                },
                // ── Functional Colors ──
                primary: {
                    DEFAULT: '#8bceff',
                    container: '#1CB4FF',
                    fixed: '#c9e6ff',
                    'fixed-dim': '#8bceff',
                },
                secondary: {
                    DEFAULT: '#ffe08c',
                    container: '#f1c000',
                },
                tertiary: {
                    DEFAULT: '#44dfab',
                    container: '#05c190',
                    fixed: '#67fcc6',
                    'fixed-dim': '#44dfab',
                },
                error: {
                    DEFAULT: '#ffb4ab',
                    container: '#93000a',
                },
                outline: {
                    DEFAULT: '#88929c',
                    variant: '#3e4851',
                },
                // Legacy aliases
                'brand-blue': '#1CB4FF',
            },
            fontFamily: {
                sans: ['Inter', 'system-ui', 'sans-serif'],
            },
            fontSize: {
                'headline-lg': ['32px', { lineHeight: '40px', letterSpacing: '-0.02em', fontWeight: '700' }],
                'headline-md': ['24px', { lineHeight: '32px', letterSpacing: '-0.01em', fontWeight: '600' }],
                'subhead-lg': ['20px', { lineHeight: '28px', fontWeight: '600' }],
                'subhead-sm': ['16px', { lineHeight: '24px', fontWeight: '600' }],
                'body-lg': ['16px', { lineHeight: '24px', fontWeight: '400' }],
                'body-sm': ['14px', { lineHeight: '20px', fontWeight: '400' }],
                'data-tabular': ['16px', { lineHeight: '24px', fontWeight: '700' }],
                'label-caps': ['12px', { lineHeight: '16px', letterSpacing: '0.05em', fontWeight: '600' }],
            },
            spacing: {
                'sidebar-width': '260px',
                'container-max': '1280px',
                'gutter': '24px',
                'margin-page': '32px',
                'stack-sm': '8px',
                'stack-md': '16px',
                'stack-lg': '24px',
            },
            borderRadius: {
                'sm': '0.375rem',
                'DEFAULT': '0.5rem',
                'md': '0.75rem',
                'lg': '1rem',
                'xl': '1.5rem',
                'full': '9999px',
            },
            animation: {
                'fade-in': 'fadeIn 0.4s ease-out',
                'skeleton-pulse': 'skeletonPulse 1.8s ease-in-out infinite',
                'glow-pulse': 'glowPulse 2s ease-in-out infinite',
            },
            keyframes: {
                fadeIn: {
                    '0%': { opacity: '0', transform: 'translateY(8px)' },
                    '100%': { opacity: '1', transform: 'translateY(0)' },
                },
                skeletonPulse: {
                    '0%, 100%': { backgroundColor: '#16202e' },
                    '50%': { backgroundColor: '#212a39' },
                },
                glowPulse: {
                    '0%, 100%': { boxShadow: '0 0 20px rgba(28, 180, 255, 0.1)' },
                    '50%': { boxShadow: '0 0 40px rgba(28, 180, 255, 0.25)' },
                },
            },
            boxShadow: {
                'glow': '0 0 20px rgba(28, 180, 255, 0.15)',
                'glow-lg': '0 0 40px rgba(28, 180, 255, 0.2)',
                'gold': '0 0 20px rgba(242, 193, 0, 0.15)',
                'card': '0 4px 24px rgba(0, 0, 0, 0.3)',
                'elevated': '0 8px 32px rgba(0, 0, 0, 0.4)',
                'smart-input': '0 0 40px rgba(28, 180, 255, 0.15)',
            },
        },
    },
    plugins: [],
}
