import { BrowserRouter as Router, Routes, Route } from 'react-router-dom';
import Sidebar from './components/Sidebar';
import Dashboard from './pages/Dashboard';
import VideoBuilder from './pages/VideoBuilder';

function App() {
  return (
    <Router>
      <div className="flex h-screen bg-gray-50">
        <Sidebar className="w-64 flex-shrink-0 border-r bg-white" />
        <main className="flex-1 overflow-auto p-8">
          <Routes>
            <Route path="/" element={<Dashboard />} />
            <Route path="/create" element={<VideoBuilder />} />
          </Routes>
        </main>
      </div>
    </Router>
  );
}

export default App;
