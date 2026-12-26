/** Minimal bilingual dictionary. Arabic is the default and the layout is right-to-left. */
export const t = {
  ar: {
    appName: 'إيرلي أرايف',
    dashboard: 'لوحة التحكم',
    modules: 'الوحدات',
    phase1: 'المرحلة الأولى',
  },
  en: { appName: 'Early Arrive', dashboard: 'Dashboard', modules: 'Modules', phase1: 'Phase 1' },
} as const;
export type Lang = keyof typeof t;
