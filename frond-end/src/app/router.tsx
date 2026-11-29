import { Navigate, Route, Routes } from 'react-router-dom'
import { useAuth } from '@/app/auth'
import { useT } from '@/app/i18n'
import { AppShell } from '@/app/AppShell'
import { LoginPage } from '@/features/auth/LoginPage'
import { PendingPage, RegisterPage } from '@/features/auth/RegisterPage'
import { DashboardPage } from '@/features/dashboard/DashboardPage'
import { BookingsPage } from '@/features/bookings/BookingsPage'
import { ServicesPage } from '@/features/services/ServicesPage'
import { MenuPage } from '@/features/menu/MenuPage'
import { OrdersPage } from '@/features/orders/OrdersPage'
import { QrPage } from '@/features/qr/QrPage'
import { SettingsPage } from '@/features/settings/SettingsPage'
import { StaffPage } from '@/features/staff/StaffPage'
import { BranchesPage } from '@/features/branches/BranchesPage'
import { CustomersPage } from '@/features/customers/CustomersPage'
import { PopupsPage } from '@/features/popups/PopupsPage'
import { DriversPage } from '@/features/drivers/DriversPage'
import { CatalogPage } from '@/features/grocery/CatalogPage'
import { LibraryPage } from '@/features/grocery/LibraryPage'
import { GroceryOrdersPage } from '@/features/grocery/GroceryOrdersPage'
import { AdminShell } from '@/admin/AdminShell'
import { AdminMerchantsPage } from '@/admin/AdminMerchantsPage'
import { AdminMetricsPage } from '@/admin/AdminMetricsPage'

/** Admins get their own tree; merchants must never reach it (spec §39). */
function AdminOnly({ children }: { children: React.ReactNode }) {
  const { user, loading } = useAuth()
  const t = useT()

  if (loading) {
    return (
      <div className="flex min-h-dvh items-center justify-center text-sm text-ink-500">
        {t.common.loading}
      </div>
    )
  }

  if (!user) return <Navigate to="/login" replace />
  if (user.role !== 'admin') return <Navigate to="/" replace />

  return <>{children}</>
}

function Protected({ children }: { children: React.ReactNode }) {
  const { user, loading } = useAuth()
  const t = useT()

  if (loading) {
    return (
      <div className="flex min-h-dvh items-center justify-center text-sm text-ink-500">
        {t.common.loading}
      </div>
    )
  }

  // Customers have their own app; only merchant users belong here (spec §34).
  if (!user || user.role === 'customer') return <Navigate to="/login" replace />

  // An admin has no tenant, so the merchant dashboard would query nothing.
  if (user.role === 'admin') return <Navigate to="/admin" replace />

  // Not yet approved (or suspended/rejected): every /merchant/* call would 403,
  // so explain the state instead of rendering an empty, erroring dashboard.
  const status = user.merchant?.status
  if (status && status !== 'approved') return <PendingPage status={status} />

  return <>{children}</>
}

export function AppRouter() {
  return (
    <Routes>
      <Route path="/login" element={<LoginPage />} />
      <Route path="/register" element={<RegisterPage />} />

      <Route path="/admin" element={<AdminOnly><AdminShell /></AdminOnly>}>
        <Route index element={<AdminMerchantsPage />} />
        <Route path="metrics" element={<AdminMetricsPage />} />
      </Route>
      <Route path="/" element={<Protected><AppShell /></Protected>}>
        <Route index element={<DashboardPage />} />
        <Route path="bookings" element={<BookingsPage />} />
        <Route path="orders" element={<OrdersPage />} />
        <Route path="services" element={<ServicesPage />} />
        <Route path="menu" element={<MenuPage />} />
        <Route path="qr" element={<QrPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="staff" element={<StaffPage />} />
        <Route path="branches" element={<BranchesPage />} />
        <Route path="customers" element={<CustomersPage />} />
        <Route path="popups" element={<PopupsPage />} />
        <Route path="drivers" element={<DriversPage />} />
        <Route path="catalog" element={<CatalogPage />} />
        <Route path="library" element={<LibraryPage />} />
        <Route path="grocery-orders" element={<GroceryOrdersPage />} />
      </Route>
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  )
}
