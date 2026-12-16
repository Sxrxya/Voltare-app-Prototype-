import React from 'react';
import { X, CheckCheck, Bell } from 'lucide-react';
import type { NotificationItem } from '../types';
import { formatShortDate } from './VoltareBrand';

interface NotificationsDrawerProps {
  open: boolean;
  items: NotificationItem[];
  onClose: () => void;
  onMarkRead: (id: string) => void;
  onMarkAllRead: () => void;
  onNavigate?: (route?: string) => void;
}

export function NotificationsDrawer({
  open,
  items,
  onClose,
  onMarkRead,
  onMarkAllRead,
  onNavigate,
}: NotificationsDrawerProps) {
  if (!open) return null;

  const unreadCount = items.filter((n) => !n.read).length;

  return (
    <div
      className="fixed inset-0 z-50 flex justify-end bg-black/40 backdrop-blur-[2px]"
      role="dialog"
      aria-modal="true"
      aria-label="Notifications"
    >
      <div className="absolute inset-0" onClick={onClose} />
      <div className="relative z-10 w-full max-w-md bg-white h-full flex flex-col border-l border-[#E9E1DE] shadow-xl">
        <div className="flex items-center justify-between px-6 py-4 border-b border-[#E9E1DE]">
          <div>
            <h2 className="text-base font-bold text-[#1E181A]">Notifications</h2>
            <p className="text-xs text-[#6D6063] tabular-nums">
              {unreadCount > 0 ? `${unreadCount} unread updates` : 'All caught up'}
            </p>
          </div>
          <div className="flex items-center gap-2">
            {unreadCount > 0 && (
              <button
                type="button"
                onClick={onMarkAllRead}
                className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-semibold text-[#74182A] hover:bg-[#F3E7E9] rounded-lg transition-colors whitespace-nowrap"
              >
                <CheckCheck className="w-3.5 h-3.5" />
                Mark all read
              </button>
            )}
            <button
              type="button"
              onClick={onClose}
              aria-label="Close notifications"
              className="min-w-[40px] min-h-[40px] flex items-center justify-center rounded-lg text-[#6D6063] hover:bg-[#F8F4F0] transition-colors"
            >
              <X className="w-5 h-5" />
            </button>
          </div>
        </div>

        <div className="flex-1 overflow-y-auto divide-y divide-[#F0E8E5]">
          {items.length === 0 ? (
            <div className="flex flex-col items-center justify-center text-center px-8 py-16">
              <Bell className="w-8 h-8 text-[#988A8D] mb-3" />
              <p className="text-sm font-semibold text-[#1E181A]">No notifications yet</p>
              <p className="text-xs text-[#6D6063] mt-1">
                Application status updates, campus drives, and new job alerts will appear here.
              </p>
            </div>
          ) : (
            items.map((n) => (
              <button
                key={n.id}
                type="button"
                onClick={() => {
                  if (!n.read) onMarkRead(n.id);
                  if (n.relatedRoute && onNavigate) {
                    onNavigate(n.relatedRoute);
                    onClose();
                  }
                }}
                className={`w-full text-left px-6 py-4 transition-colors hover:bg-[#F8F4F0] ${
                  n.read ? 'bg-white' : 'bg-[#FBF6F7]'
                }`}
              >
                <div className="flex items-start justify-between gap-3">
                  <p className={`text-sm ${n.read ? 'font-medium text-[#1E181A]' : 'font-bold text-[#1E181A]'}`}>
                    {n.title}
                  </p>
                  <span className="text-[11px] text-[#988A8D] whitespace-nowrap tabular-nums shrink-0">
                    {formatShortDate(n.createdAt)}
                  </span>
                </div>
                <p className="text-xs text-[#6D6063] mt-1 leading-relaxed">{n.message}</p>
                {!n.read && (
                  <p className="text-[11px] font-semibold text-[#74182A] mt-2">Unread · Tap to view</p>
                )}
              </button>
            ))
          )}
        </div>
      </div>
    </div>
  );
}
