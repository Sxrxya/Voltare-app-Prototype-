import React, { useCallback, useEffect, useState } from 'react';
import type { AuthUser, NotificationItem } from './types';
import { apiRequest, setAuthToken } from './lib/api';
import { SplashScreen } from './components/SplashScreen';
import { AuthViews } from './components/AuthViews';
import { CandidateWorkspace } from './components/CandidateWorkspace';
import { CollegeWorkspace } from './components/CollegeWorkspace';
import { AdminConsole } from './components/AdminConsole';
import { NotificationsDrawer } from './components/NotificationsDrawer';
import { OfflineIndicator } from './components/PWAControls';

export default function App() {
  const [showSplash, setShowSplash] = useState(true);
  const [user, setUser] = useState<AuthUser | null>(null);
  const [notifications, setNotifications] = useState<NotificationItem[]>([]);
  const [notificationsOpen, setNotificationsOpen] = useState(false);
  const [externalNavTarget, setExternalNavTarget] = useState<string | null>(null);

  const loadNotifications = useCallback(async () => {
    try {
      const res = await apiRequest<{ items: NotificationItem[] }>('/notifications');
      setNotifications(res.items);
    } catch {
      // ignore if signed out
    }
  }, []);

  useEffect(() => {
    if (user) {
      loadNotifications();
    } else {
      setNotifications([]);
    }
  }, [user, loadNotifications]);

  function handleAuthenticated(token: string, authedUser: AuthUser) {
    setAuthToken(token);
    setUser(authedUser);
  }

  async function handleRefreshSession() {
    try {
      const res = await apiRequest<{ user: AuthUser }>('/auth/me');
      setUser(res.user);
    } catch {
      handleLogout();
    }
  }

  function handleLogout() {
    setAuthToken(null);
    setUser(null);
    setNotifications([]);
    setNotificationsOpen(false);
  }

  async function handleMarkNotificationRead(id: string) {
    setNotifications((prev) => prev.map((n) => (n.id === id ? { ...n, read: true } : n)));
    await apiRequest(`/notifications/${encodeURIComponent(id)}/read`, { method: 'PATCH' }).catch(
      () => {}
    );
  }

  async function handleMarkAllRead() {
    setNotifications((prev) => prev.map((n) => ({ ...n, read: true })));
    await apiRequest('/notifications/read-all', { method: 'POST' }).catch(() => {});
  }

  if (showSplash) {
    return <SplashScreen onComplete={() => setShowSplash(false)} />;
  }

  if (!user) {
    return (
      <>
        <AuthViews onAuthenticated={handleAuthenticated} />
        <OfflineIndicator />
      </>
    );
  }

  return (
    <>
      {user.role === 'candidate' && (
        <CandidateWorkspace
          user={user}
          notifications={notifications}
          onOpenNotifications={() => setNotificationsOpen(true)}
          onUserUpdated={setUser}
          onRefreshNotifications={loadNotifications}
          onLogout={handleLogout}
          externalNavTarget={externalNavTarget}
          onClearExternalNav={() => setExternalNavTarget(null)}
        />
      )}

      {user.role === 'college' && (
        <CollegeWorkspace
          user={user}
          notifications={notifications}
          onOpenNotifications={() => setNotificationsOpen(true)}
          onRefreshSession={handleRefreshSession}
          onLogout={handleLogout}
        />
      )}

      {user.role === 'admin' && (
        <AdminConsole
          user={user}
          notifications={notifications}
          onOpenNotifications={() => setNotificationsOpen(true)}
          onLogout={handleLogout}
        />
      )}

      <NotificationsDrawer
        open={notificationsOpen}
        items={notifications}
        onClose={() => setNotificationsOpen(false)}
        onMarkRead={handleMarkNotificationRead}
        onMarkAllRead={handleMarkAllRead}
        onNavigate={(route) => setExternalNavTarget(route || null)}
      />
      <OfflineIndicator />
    </>
  );
}
