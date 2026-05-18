import { Link } from 'react-router-dom';
import { PlayCircle, UploadBlock, BarChart3, Clock } from 'lucide-react';

export default function Dashboard() {
  const stats = [
    { label: 'Videos Generated', value: '12', icon: PlayCircle },
    { label: 'Videos Uploaded', value: '8', icon: UploadBlock },
    { label: 'Total Views', value: '4.2k', icon: BarChart3 },
    { label: 'Upcoming Publishes', value: '3', icon: Clock },
  ];

  return (
    <div className="max-w-6xl mx-auto space-y-8">
      <div className="flex items-center justify-between">
        <h2 className="text-3xl font-bold tracking-tight">Dashboard</h2>
        <Link 
          to="/create" 
          className="bg-red-600 hover:bg-red-700 text-white px-4 py-2 rounded-md font-medium transition-colors"
        >
          Create New Video
        </Link>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4">
        {stats.map((stat) => (
          <div key={stat.label} className="bg-white p-6 rounded-xl border shadow-sm">
            <div className="flex items-center gap-4">
              <div className="p-3 bg-red-50 text-red-600 rounded-lg">
                <stat.icon className="w-6 h-6" />
              </div>
              <div>
                <p className="text-sm font-medium text-gray-500">{stat.label}</p>
                <p className="text-2xl font-bold text-gray-900">{stat.value}</p>
              </div>
            </div>
          </div>
        ))}
      </div>

      <div className="bg-white rounded-xl border shadow-sm overflow-hidden">
        <div className="px-6 py-4 border-b">
          <h3 className="text-lg font-medium">Recent Activity</h3>
        </div>
        <div className="divide-y">
          {[1,2,3].map((i) => (
            <div key={i} className="px-6 py-4 flex items-center justify-between">
              <div className="flex items-center gap-4">
                <div className="w-16 h-10 bg-gray-100 rounded flex items-center justify-center text-xs text-gray-400">Thumb</div>
                <div>
                  <p className="font-medium">10 Facts About Space #{i}</p>
                  <p className="text-sm text-gray-500">Generated 2 days ago</p>
                </div>
              </div>
              <span className="inline-flex items-center px-2.5 py-0.5 rounded-full text-xs font-medium bg-green-100 text-green-800">
                Uploaded
              </span>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
