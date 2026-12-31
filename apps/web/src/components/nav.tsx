import Link from 'next/link';

const ITEMS: [string, string][] = [
  ['/', 'الرئيسية'],
  ['/inbox', 'صندوق الرسائل'],
  ['/tasks', 'المهام'],
  ['/approvals', 'الموافقات'],
  ['/rfqs', 'طلبات عروض الأسعار'],
  ['/shipments', 'الشحنات الجوية'],
  ['/customers', 'العملاء'],
  ['/suppliers', 'الموردين والوكلاء'],
  ['/settings', 'فرق العمل والتنبيهات'],
  ['/simulator', 'تجربة رسالة واتساب'],
];
const ADMIN: [string, string][] = [['/users', 'المستخدمين والصلاحيات']];

export function Nav({ admin = false }: { admin?: boolean }) {
  return (
    <nav className="flex flex-col gap-1">
      {[...ITEMS, ...(admin ? ADMIN : [])].map(([href, label]) => (
        <Link
          key={href}
          href={href}
          className="rounded-lg px-3 py-2 text-sm text-sand/90 transition hover:bg-white/10 hover:text-white"
        >
          {label}
        </Link>
      ))}
    </nav>
  );
}
