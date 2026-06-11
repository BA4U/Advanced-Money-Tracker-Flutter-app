import { BrowserRouter, Routes, Route, Navigate } from 'react-router-dom';
import { AuthProvider } from './contexts/AuthContext';
import { WorkspaceProvider } from './contexts/WorkspaceContext';
import { Layout } from './components/Layout';
import { ProtectedRoute } from './components/ProtectedRoute';
import { Login } from './pages/Login';
import { Signup } from './pages/Signup';
import { Dashboard } from './pages/Dashboard';
import { Transactions } from './pages/Transactions';
import { Budget } from './pages/Budget';
import { Reports } from './pages/Reports';
import { AICoach } from './pages/AICoach';
import { Settings } from './pages/Settings';
import { InviteRedirect } from './pages/InviteRedirect';
import { Profile } from './pages/Profile';
import { Scheduled } from './pages/Scheduled';
import { Goals } from './pages/Goals';
import { Trips } from './pages/Trips';
import { TripDetail } from './pages/TripDetail';
import { Loans } from './pages/Loans';

import { ToastProvider } from './contexts/ToastContext';

function App() {
  return (
    <AuthProvider>
      <ToastProvider>
        <WorkspaceProvider>
          <BrowserRouter>
            <Routes>
              {/* Public Routes */}
              <Route path="/login" element={<Login />} />
              <Route path="/signup" element={<Signup />} />
              <Route path="/invite" element={<InviteRedirect />} />

              {/* Protected Routes */}
              <Route
                path="/"
                element={
                  <ProtectedRoute>
                    <Layout />
                  </ProtectedRoute>
                }
              >
                <Route index element={<Dashboard />} />
                <Route path="transactions" element={<Transactions />} />
                <Route path="budget" element={<Budget />} />
                <Route path="reports" element={<Reports />} />
                <Route path="ai-coach" element={<AICoach />} />
                <Route path="settings" element={<Settings />} />
                <Route path="profile" element={<Profile />} />
                <Route path="scheduled" element={<Scheduled />} />
                <Route path="goals" element={<Goals />} />
                <Route path="trips" element={<Trips />} />
                <Route path="trips/:id" element={<TripDetail />} />
                <Route path="loans" element={<Loans />} />
              </Route>

              {/* Redirect unknown routes */}
              <Route path="*" element={<Navigate to="/" />} />
            </Routes>
          </BrowserRouter>
        </WorkspaceProvider>
      </ToastProvider>
    </AuthProvider>
  )
}

export default App
