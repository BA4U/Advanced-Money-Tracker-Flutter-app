/** @type {import('tailwindcss').Config} */
export default {
    content: [
        "./index.html",
        "./src/**/*.{js,ts,jsx,tsx}",
    ],
    theme: {
        extend: {
            colors: {
                brand: {
                    primary: '#00A3FF',  // Azure Blue
                    glow: '#60CFFF',     // Cyan Glow
                    dark: '#0B0F19',     // Deep Background
                    card: '#111827',     // Card Surface
                    emerald: '#10B981',  // Income/Success
                    rose: '#EF4444',     // Expense/Error
                    text: '#F9FAFB',     // Main Text
                    muted: '#9CA3AF',    // Muted Text
                }
            },
            fontFamily: {
                sans: ['Inter', 'system-ui', 'sans-serif'],
            },
            animation: {
                'fade-in': 'fadeIn 0.5s ease-out',
                'float': 'float 3s ease-in-out infinite',
            },
            keyframes: {
                fadeIn: {
                    '0%': { opacity: '0', transform: 'translateY(10px)' },
                    '100%': { opacity: '1', transform: 'translateY(0)' },
                },
                float: {
                    '0%, 100%': { transform: 'translateY(0)' },
                    '50%': { transform: 'translateY(-10px)' },
                }
            }
        },
    },
    plugins: [],
}
