'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import {
  Building2,
  ClipboardList,
  FileQuestion,
  FlaskConical,
  Handshake,
  LayoutDashboard,
  MessagesSquare,
  Plane,
  Settings2,
  ShieldCheck,
  Stamp,
  type LucideIcon,
} from 'lucide-react';

type Item = { href: string; label: string; icon: LucideIcon };
type Group = { title?: string; items: Item[] };

const GROUPS: Group[] = [
  {
    items: [
      { href: '/', label: 'الرئيسية', icon: LayoutDashboard },
      { href: '/inbox', label: 'صندوق الرسائل', icon: MessagesSquare },
      { href: '/tasks', label: 'المهام', icon: ClipboardList },
      { href: '/approvals', label: 'الموافقات', icon: Stamp },
    ],
  },
  {
    title: 'التشغيل',
    items: [
      { href: '/rfqs', label: 'طلبات عروض الأسعار', icon: FileQuestion },
      { href: '/shipments', label: 'الشحنات الجوية', icon: Plane },
      { href: '/customers', label: 'العملاء', icon: Building2 },
      { href: '/suppliers', label: 'الموردين والوكلاء', icon: Handshake },
    ],
  },
  {
    title: 'الإعدادات',
    items: [
      { href: '/settings', label: 'فرق العمل والتنبيهات', icon: Settings2 },
      { href: '/simulator', label: 'تجربة رسالة واتساب', icon: FlaskConical },
    ],
  },
];
const ADMIN: Item = { href: '/users', label: 'المستخدمين والصلاحيات', icon: ShieldCheck };

export function Nav({ admin = false, hidden = [] }: { admin?: boolean; hidden?: string[] }) {
  const path = usePathname();
  const active = (href: string) => (href === '/' ? path === '/' : path === href || path.startsWith(href + '/'));
  const groups = GROUPS.map((g, i) => ({
    ...g,
    items: [...g.items, ...(i === GROUPS.length - 1 && admin ? [ADMIN] : [])].filter((x) => !hidden.includes(x.href)),
  }));

  return (
    <nav className="flex gap-1 overflow-x-auto md:flex-col md:gap-5 md:overflow-visible">
      {groups.map((g, gi) => (
        <div key={gi} className="flex gap-1 md:flex-col">
          {g.title && (
            <div className="hidden px-3 pb-1 text-[11px] font-medium text-sand/45 md:block">{g.title}</div>
          )}
          {g.items.map(({ href, label, icon: Icon }) => {
            const on = active(href);
            return (
              <Link
                key={href}
                href={href}
                aria-current={on ? 'page' : undefined}
                className={`group relative flex shrink-0 items-center gap-3 rounded-lg px-3 py-2 text-sm transition-colors ${
                  on ? 'bg-sand font-semibold text-navy' : 'text-sand/80 hover:bg-white/8 hover:text-white'
                }`}
              >
                {on && <span className="absolute inset-y-2 -right-4 hidden w-1 rounded-l bg-orange md:block" />}
                <Icon
                  size={18}
                  strokeWidth={on ? 2.2 : 1.8}
                  className={`shrink-0 transition-transform group-hover:scale-110 ${on ? 'text-orange' : ''}`}
                />
                <span className="whitespace-nowrap">{label}</span>
              </Link>
            );
          })}
        </div>
      ))}
    </nav>
  );
}
