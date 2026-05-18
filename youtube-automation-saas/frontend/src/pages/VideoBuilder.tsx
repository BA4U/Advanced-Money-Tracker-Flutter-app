import { useState } from 'react';
import { Wand2, Loader2 } from 'lucide-react';

export default function VideoBuilder() {
  const [niche, setNiche] = useState('');
  const [isGenerating, setIsGenerating] = useState(false);
  const [generatedScript, setGeneratedScript] = useState<string | null>(null);

  const handleGenerate = async () => {
    setIsGenerating(true);
    // Simulate API call to backend AI endpoint
    setTimeout(() => {
      setGeneratedScript("Welcome to today's short! Did you know that Jupiter is so large that over 1,300 Earths could fit inside it?...");
      setIsGenerating(false);
    }, 2000);
  };

  return (
    <div className="max-w-4xl mx-auto space-y-8">
      <div>
        <h2 className="text-3xl font-bold tracking-tight">Create New Video</h2>
        <p className="text-gray-500 mt-2">Enter a topic and let AI handle the scripting, voiceover, and editing.</p>
      </div>

      <div className="bg-white p-6 rounded-xl border shadow-sm space-y-6">
        <div>
          <label htmlFor="niche" className="block text-sm font-medium text-gray-700 mb-2">
            Video Topic or Niche
          </label>
          <div className="flex gap-4">
            <input
              id="niche"
              type="text"
              value={niche}
              onChange={(e) => setNiche(e.target.value)}
              placeholder="e.g., Interesting space facts, productivity tips..."
              className="flex-1 px-4 py-2 border rounded-md focus:ring-2 focus:ring-red-500 focus:border-red-500 outline-none"
            />
            <button
              onClick={handleGenerate}
              disabled={!niche || isGenerating}
              className="bg-red-600 hover:bg-red-700 disabled:opacity-50 text-white px-6 py-2 rounded-md font-medium transition-colors flex items-center gap-2"
            >
              {isGenerating ? <Loader2 className="w-5 h-5 animate-spin" /> : <Wand2 className="w-5 h-5" />}
              {isGenerating ? 'Generating...' : 'Auto-Generate'}
            </button>
          </div>
        </div>

        {generatedScript && (
          <div className="pt-6 border-t space-y-6 animate-in fade-in slide-in-from-bottom-4">
            <div>
              <h3 className="font-medium text-lg mb-4">Step 1: Review AI Content</h3>
              <div className="space-y-4">
                <div>
                  <label className="block text-sm font-medium text-gray-700 mb-2">Generated Title</label>
                  <input type="text" defaultValue="5 Mind-Blowing Facts About Jupiter That Will Shock You! 🪐" className="w-full px-4 py-2 border rounded-md" />
                </div>
                <div>
                  <label className="block text-sm font-medium text-gray-700 mb-2">Script</label>
                  <textarea rows={5} defaultValue={generatedScript} className="w-full px-4 py-2 border rounded-md" />
                </div>
              </div>
            </div>

            <div className="pt-6 border-t flex justify-end">
              <button className="bg-gray-900 hover:bg-black text-white px-6 py-2 rounded-md font-medium transition-colors">
                Generate Audio & Video
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
