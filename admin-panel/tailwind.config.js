import forms from '@tailwindcss/forms';
/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{ts,tsx}'],
  theme: {
    extend: {
      fontFamily: { sans: ['Inter', 'ui-sans-serif', 'system-ui', 'sans-serif'] },
      colors: {
        brand: { 50: '#fdf3ee', 100: '#fce4d8', 200: '#f8c5ae', 500: '#e0602c', 600: '#c9481c', 700: '#a63a15', 800: '#852f13' },
        ink: { DEFAULT: '#111827', soft: '#6b7280' },
        sidebar: { DEFAULT: '#14171c', hover: '#1e232a', active: '#262b33', text: '#9aa3af' },
      },
      boxShadow: { card: '0 1px 2px rgba(16,24,40,.04), 0 1px 3px rgba(16,24,40,.06)' },
    },
  },
  plugins: [forms],
};
