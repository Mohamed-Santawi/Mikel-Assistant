export const STATUS_AR: Record<string, string> = {
  DRAFT: 'مسودة',
  BOOKED: 'محجوزة',
  RECEIVED: 'مستلمة',
  DEPARTED: 'غادرت',
  ARRIVED: 'وصلت',
  CLEARED: 'مخلّصة',
  DELIVERED: 'مسلّمة',
  OPS_CLOSED: 'اكتملت العمليات',
  INVOICED: 'مفوترة',
  CLOSED: 'مغلقة',
  CANCELLED: 'ملغاة',
  OPEN: 'مفتوحة',
  IN_PROGRESS: 'قيد التنفيذ',
  WAITING: 'بانتظار',
  DONE: 'منجزة',
  WAITING_STAFF: 'بانتظار الموظف',
  WAITING_CUSTOMER: 'بانتظار العميل',
  REQUESTED: 'بانتظار العروض',
  ANSWERED: 'تم الاختيار',
  LAPSED: 'انتهت',
  PROMOTED: 'تحولت لسعر',
  PENDING: 'قيد الإرسال',
  SENT: 'أُرسل',
  FAILED: 'فشل',
  RESPONDED: 'رد',
  NO_RESPONSE: 'لم يرد',
  QUEUED: 'في الطابور',
  DELIVERED_MSG: 'وصلت',
  READ: 'قُرئت',
  ACTIVE: 'نشط',
  PROSPECT: 'محتمل',
};
export const INTENT_AR: Record<string, string> = {
  SHIPMENT_STATUS: 'حالة شحنة',
  INVOICE: 'فواتير',
  QUOTE_REQUEST: 'طلب سعر',
  QUOTE_STATUS: 'متابعة عرض',
  BOOKING_REQUEST: 'حجز',
  COMPLAINT: 'شكوى',
  DOCUMENTS: 'مستندات',
  HUMAN: 'يطلب موظف',
  GREETING: 'تحية',
  SUPPLIER_QUOTE: 'عرض مورد',
  OTHER: 'أخرى',
};
export const MODE_AR: Record<string, string> = {
  AIR: 'جوي',
  OCEAN: 'بحري',
  ROAD: 'بري',
  CUSTOMS: 'تخليص',
  WAREHOUSE: 'تخزين',
};
export const PRIORITY_AR: Record<string, string> = { CRITICAL: 'حرجة', HIGH: 'عالية', NORMAL: 'عادية', LOW: 'منخفضة' };
export const fmtDate = (d?: string | null) =>
  d
    ? new Date(d).toLocaleString('ar-SA-u-nu-latn', {
        dateStyle: 'medium',
        timeStyle: 'short',
        timeZone: 'Asia/Riyadh',
      })
    : '—';
export const fmtDay = (d?: string | null) =>
  d ? new Date(d).toLocaleDateString('ar-SA-u-nu-latn', { dateStyle: 'medium', timeZone: 'Asia/Riyadh' }) : '—';
