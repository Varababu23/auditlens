// Approximation of the app's (missing) tailwind config: maps the CSS variables in styles/tokens.css to utility colours.
const scale = (n) => Object.fromEntries([50,100,200,300,400,500,600,700,800,900].map(k => [k, `var(--color-${n}-${k})`]))
export default {
  content: ['./index.html', './src/**/*.{ts,tsx}'], darkMode: 'class',
  theme: { extend: {
    colors: { primary: { ...scale('primary'), content: 'var(--color-text-primary)' }, secondary: { content: 'var(--color-text-secondary)' },
      muted: { content: 'var(--color-text-muted)' }, accent: scale('accent'), warning: scale('warning'), danger: scale('danger'), info: scale('info'),
      neutral: scale('neutral'), surface: 'var(--color-surface)', bg: 'var(--color-bg)', brand: 'var(--color-brand)' },
    fontFamily: { sans: ['var(--font-sans)'], mono: ['var(--font-mono)'] } } },
}
