import type { Metadata } from 'next';
import './globals.css';
import { Nav } from '@/components/nav';
import { DEMO_USERS, currentUser } from '@/lib/api';
import { switchUser } from './actions';

export const metadata: Metadata = { title: 'إيرلي أرايف — نظام التشغيل', description: 'Early Arrive ERP' };

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const me = await currentUser();
  return (
    <html lang="ar" dir="rtl">
      <body className="min-h-screen font-sans antialiased">
        <div className="flex min-h-screen">
          <aside className="w-60 shrink-0 bg-navy p-4 text-sand">
            <div className="mb-8 border-b-4 border-orange pb-4">
              <div className="text-xl font-bold tracking-wide">EARLY ARRIVE</div>
              <div className="text-xs text-sand/70">إيرلي أرايف — نظام التشغيل</div>
            </div>
            <Nav />
          </aside>
          <div className="flex-1">
            <header className="flex items-center justify-end gap-3 border-b border-mist/30 bg-white px-8 py-3 text-sm">
              <span className="rounded bg-orange/15 px-2 py-0.5 text-xs text-orange">وضع العرض التجريبي</span>
              <form action={switchUser} className="flex items-center gap-2">
                <span className="text-navy-700">المستخدم:</span>
                <select name="user" defaultValue={me.id} className="rounded border border-mist/50 px-2 py-1">
                  {DEMO_USERS.map((u) => (
                    <option key={u.id} value={u.id}>
                      {u.name}
                    </option>
                  ))}
                </select>
                <button className="rounded bg-navy px-3 py-1 text-sand">تبديل</button>
              </form>
            </header>
            <main className="mx-auto max-w-6xl p-8">{children}</main>
          </div>
        </div>
      </body>
    </html>
  );
}
