import type { Metadata } from 'next';
import './globals.css';

export const metadata: Metadata = { title: 'إيرلي أرايف — نظام التشغيل', description: 'Early Arrive ERP' };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ar" dir="rtl">
      <body className="min-h-screen font-sans antialiased">{children}</body>
    </html>
  );
}
