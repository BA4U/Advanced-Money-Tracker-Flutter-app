import { Link, useLocation } from 'react-router-dom';
import { Home, PlusSquare, Calendar, Settings } from 'lucide-react';

export default function Sidebar({ className = '' }: { className?: string }) {
  const location = useLocation();

  const navItems = [
    { name: 'Dashboard', path: '/', icon: Home },
    { name: 'Create Video', path: '/create', icon: PlusSquare },
    { name: 'Content Calendar', path: '/calendar', icon: Calendar },
    { name: 'Settings', path: '/settings', icon: Settings },
  ];

  return (
    <aside className={`flex flex-col py-6 px-4 ${className}`}>
      <div className="flex items-center gap-3 px-2 mb-8">
        <div className="w-8 h-8 rounded-lg outline font-bold flex items-center justify-center text-red-600 outline-red-600 bg-red-50">YT</div>
        <h1 className="font-bold text-xl tracking-tight">AutoTube</h1>
      </div>
      <nav className="flex-1 space-y-1">
        {navItems.map((item) => {
          const isActive = location.pathname === item.path;
          return (
            <Link
              key={item.name}
              to={item.path}
              className={`flex items-center gap-3 px-3 py-2 rounded-md text-sm font-medium transition-colors ${
                isActive 
                  ? 'bg-gray-100 text-gray-900' 
                  : 'text-gray-600 hover:bg-gray-50 hover:text-gray-900'
              }`}
            >
              <item.icon className="w-5 h-5" />
              {item.name}
            </Link>
          );
        })}
      </nav>
    </aside>
  );
}
