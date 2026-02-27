'use client';

import { useState, useEffect, useRef } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { MessageCircle, Target, Send, Sparkles, Receipt, PieChart, Wallet, CheckCircle } from 'lucide-react';

type DemoType = 'categories' | 'goals' | 'chat';

function SpendingCategories() {
  const categories = [
    { name: 'Needs', amount: 17750, percent: 50, color: '#EF4444', icon: '🏠' },
    { name: 'Wants', amount: 7100, percent: 20, color: '#F59E0B', icon: '🛍️' },
    { name: 'Savings', amount: 10650, percent: 30, color: '#10B981', icon: '💰' },
  ];

  return (
    <div className="bg-gradient-to-br from-[#111827]/70 to-[#0B0F19] rounded-2xl border border-white/10 p-8">
      <div className="flex items-center justify-between mb-10">
        <div>
          <h4 className="text-2xl font-semibold">Monthly Breakdown</h4>
          <p className="text-gray-500 text-lg">January 2026</p>
        </div>
        <div className="text-right">
          <div className="text-4xl font-bold">₹35,500</div>
          <p className="text-gray-500">Total Spent</p>
        </div>
      </div>

      <div className="flex gap-16 items-center">
        <div className="relative w-64 h-64 flex-shrink-0">
          <svg viewBox="0 0 36 36" className="w-full h-full -rotate-90">
            <circle cx="18" cy="18" r="15.9" fill="none" stroke="#EF4444" strokeWidth="4" strokeDasharray="50 100" />
            <circle cx="18" cy="18" r="15.9" fill="none" stroke="#F59E0B" strokeWidth="4" strokeDasharray="20 100" strokeDashoffset="-50" />
            <circle cx="18" cy="18" r="15.9" fill="none" stroke="#10B981" strokeWidth="4" strokeDasharray="30 100" strokeDashoffset="-70" />
          </svg>
          <div className="absolute inset-0 flex items-center justify-center">
            <div className="text-center">
              <p className="text-lg text-gray-400">Savings</p>
              <p className="text-4xl font-bold text-emerald">30%</p>
            </div>
          </div>
        </div>

        <div className="flex-1 space-y-4">
          {categories.map((cat, idx) => (
            <motion.div
              key={cat.name}
              initial={{ opacity: 0, x: -25 }}
              animate={{ opacity: 1, x: 0 }}
              transition={{ delay: idx * 0.15 }}
              className="flex items-center justify-between p-5 rounded-xl bg-white/5"
            >
              <div className="flex items-center gap-4">
                <div className="w-5 h-5 rounded-full" style={{ backgroundColor: cat.color }} />
                <span className="text-xl">{cat.icon} {cat.name}</span>
              </div>
              <div className="text-right">
                <span className="text-xl font-semibold">₹{cat.amount.toLocaleString()}</span>
                <span className="text-gray-500 text-lg ml-3">({cat.percent}%)</span>
              </div>
            </motion.div>
          ))}
        </div>
      </div>

      <div className="mt-10 pt-6 border-t border-white/10">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-3">
            <CheckCircle className="w-6 h-6 text-emerald" />
            <span className="text-emerald font-medium text-lg">On track with 50/30/20 rule!</span>
          </div>
          <span className="text-gray-500">Goal: 30% savings</span>
        </div>
      </div>
    </div>
  );
}

function FinancialGoals() {
  const goals = [
    { name: 'MacBook Pro', current: 300000, target: 300000, daysLeft: 0, completed: true, color: '#10B981', icon: '💻' },
    { name: 'Goa Trip', current: 60000, target: 150000, daysLeft: 0, completed: false, color: '#00A3FF', icon: '✈️', percentComplete: 40 },
  ];

  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between mb-6">
        <h4 className="text-2xl font-semibold">Your Goals</h4>
        <button className="text-[#00A3FF] text-lg hover:underline">View All →</button>
      </div>

      {goals.map((goal, idx) => {
        const progress = goal.completed ? 100 : (goal.percentComplete || 0);
        return (
          <motion.div
            key={goal.name}
            initial={{ opacity: 0, y: 30 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ delay: idx * 0.1 }}
            className={`rounded-2xl border p-7 ${goal.completed ? 'bg-emerald/5 border-emerald/30' : 'bg-white/5 border-white/10'}`}
          >
            <div className="flex items-center justify-between mb-5">
              <div className="flex items-center gap-5">
                <div 
                  className="w-14 h-14 rounded-xl flex items-center justify-center text-2xl"
                  style={{ backgroundColor: `${goal.color}15`, border: `1px solid ${goal.color}30` }}
                >
                  {goal.icon}
                </div>
                <div>
                  <div className="flex items-center gap-3">
                    <p className="font-semibold text-xl">{goal.name}</p>
                    {goal.completed && (
                      <span className="px-3 py-1 bg-emerald/20 text-emerald text-sm rounded-full font-medium">Completed!</span>
                    )}
                  </div>
                  <p className="text-gray-500 text-base">
                    {goal.completed ? 'Purchased! 🎉' : `${100 - (goal.percentComplete || 0)}% more needed`}
                  </p>
                </div>
              </div>
              <div className="text-right">
                <p className="font-bold text-2xl" style={{ color: goal.completed ? '#10B981' : goal.color }}>
                  ₹{goal.current.toLocaleString()}
                </p>
                <p className="text-gray-500">of ₹{goal.target.toLocaleString()}</p>
              </div>
            </div>
            <div className="h-4 bg-[#0B0F19] rounded-full overflow-hidden">
              <motion.div
                className="h-full rounded-full"
                style={{ 
                  backgroundColor: goal.completed ? '#10B981' : goal.color,
                  boxShadow: `0 0 15px ${goal.completed ? '#10B98150' : goal.color + '50'}`
                }}
                initial={{ width: '0%' }}
                animate={{ width: `${progress}%` }}
                transition={{ duration: 1.2, delay: idx * 0.2 }}
              />
            </div>
            {!goal.completed && (
              <div className="mt-4 flex justify-between text-base">
                <span style={{ color: goal.color }}>{progress}% complete</span>
                <span className="text-gray-500">₹{(goal.target - goal.current).toLocaleString()} more needed</span>
              </div>
            )}
          </motion.div>
        );
      })}
    </div>
  );
}

function DemoChat() {
  const [stage, setStage] = useState<'idle' | 'typing' | 'sent' | 'response'>('idle');
  const [typedText, setTypedText] = useState('');
  const isMounted = useRef(true);

  const fullText = "How much did I spend this month?";
  
  useEffect(() => {
    isMounted.current = true;
    
    const runDemo = () => {
      if (!isMounted.current) return;
      
      // Start typing
      setStage('idle');
      setTypedText('');
      
      setTimeout(() => {
        if (!isMounted.current) return;
        setStage('typing');
      }, 500);
      
      // Type the message
      let charIndex = 0;
      const typeInterval = setInterval(() => {
        if (!isMounted.current) {
          clearInterval(typeInterval);
          return;
        }
        if (charIndex < fullText.length) {
          setTypedText(fullText.slice(0, charIndex + 1));
          charIndex++;
        } else {
          clearInterval(typeInterval);
          setStage('sent');
          
          // After typing done, show AI response
          setTimeout(() => {
            if (isMounted.current) setStage('response');
          }, 600);
        }
      }, 50);
      
      return () => clearInterval(typeInterval);
    };

    runDemo();
    
    return () => {
      isMounted.current = false;
    };
  }, []);

  return (
    <div className="bg-gradient-to-br from-[#111827]/70 to-[#0B0F19] rounded-2xl border border-white/10 h-[480px] flex flex-col">
      <div className="flex-1 p-8 flex flex-col justify-center">
        <AnimatePresence mode="wait">
          {stage === 'idle' && (
            <motion.div
              key="idle"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              className="flex flex-col items-center justify-center text-center h-full"
            >
              <Sparkles className="w-16 h-16 text-[#00A3FF]/30 mb-4" />
              <p className="text-gray-200 text-xl font-medium mb-2">Ask me anything!</p>
              <p className="text-gray-500 text-base">Your personal AI financial advisor</p>
            </motion.div>
          )}

          {stage === 'typing' && (
            <motion.div
              key="typing"
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: -20 }}
              className="flex gap-5 flex-row-reverse"
            >
              <div className="w-12 h-12 rounded-full bg-yellow-400/20 flex items-center justify-center flex-shrink-0">
                <MessageCircle className="w-6 h-6 text-yellow-400" />
              </div>
              <div className="bg-gradient-to-r from-yellow-400 to-orange-500 text-black p-6 rounded-2xl rounded-tr-none max-w-[60%]">
                <p className="text-lg">{typedText}<span className="animate-pulse">|</span></p>
              </div>
            </motion.div>
          )}

          {stage === 'sent' && (
            <motion.div
              key="sent"
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: -20 }}
              className="flex gap-5 flex-row-reverse"
            >
              <div className="w-12 h-12 rounded-full bg-yellow-400/20 flex items-center justify-center flex-shrink-0">
                <MessageCircle className="w-6 h-6 text-yellow-400" />
              </div>
              <div className="bg-gradient-to-r from-yellow-400 to-orange-500 text-black p-6 rounded-2xl rounded-tr-none max-w-[60%]">
                <p className="text-lg">{fullText}</p>
              </div>
            </motion.div>
          )}

          {stage === 'response' && (
            <motion.div
              key="response"
              initial={{ opacity: 0, y: 30 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0 }}
              className="space-y-6"
            >
              {/* User message - RIGHT SIDE */}
              <div className="flex gap-5 flex-row-reverse">
                <div className="w-12 h-12 rounded-full bg-yellow-400/20 flex items-center justify-center flex-shrink-0">
                  <MessageCircle className="w-6 h-6 text-yellow-400" />
                </div>
                <div className="bg-gradient-to-r from-yellow-400 to-orange-500 text-black p-6 rounded-2xl rounded-tr-none max-w-[60%]">
                  <p className="text-lg">{fullText}</p>
                </div>
              </div>
              
              {/* AI Response - LEFT SIDE */}
              <div className="flex gap-5">
                <div className="w-12 h-12 rounded-full bg-[#00A3FF]/20 flex items-center justify-center flex-shrink-0">
                  <MessageCircle className="w-6 h-6 text-[#00A3FF]" />
                </div>
                <div className="bg-white/5 border border-[#00A3FF]/20 p-6 rounded-2xl rounded-tl-none max-w-[70%]">
                  <p className="text-lg">Based on your spending this month, you spent <span className="text-red-400 font-semibold">₹17,750 on Needs</span>, <span className="text-yellow-400 font-semibold">₹7,100 on Wants</span>, and saved <span className="text-emerald font-semibold">₹10,650</span>! 📊</p>
                  <p className="text-gray-400 text-base mt-2">That's 30% savings - you're doing great!</p>
                </div>
              </div>
            </motion.div>
          )}
        </AnimatePresence>
      </div>

      {/* Input area - always visible but just for show */}
      <div className="p-6 border-t border-white/10 pointer-events-none">
        <div className="flex items-center gap-4 bg-white/5 rounded-2xl px-6 py-4 opacity-60">
          <Sparkles className="w-5 h-5 text-[#00A3FF]" />
          <div className="flex-1 text-lg text-gray-400">Ask about your finances...</div>
          <div className="w-12 h-12 rounded-full bg-[#00A3FF]/50 flex items-center justify-center">
            <Send className="w-5 h-5 text-white/50" />
          </div>
        </div>
      </div>
    </div>
  );
}

export default function Experience() {
  const [activeDemo, setActiveDemo] = useState<DemoType>('categories');
  const isMounted = useRef(true);

  useEffect(() => {
    isMounted.current = true;
    
    const runDemo = () => {
      if (!isMounted.current) return;
      setActiveDemo('categories');
      
      setTimeout(() => {
        if (isMounted.current) setActiveDemo('goals');
      }, 5000);
      
      setTimeout(() => {
        if (isMounted.current) setActiveDemo('chat');
      }, 10000);
      
      setTimeout(() => {
        if (isMounted.current) setActiveDemo('categories');
      }, 18000);
    };

    const initialDelay = setTimeout(runDemo, 1500);
    const intervalId = setInterval(runDemo, 20000);
    
    return () => {
      isMounted.current = false;
      clearTimeout(initialDelay);
      clearInterval(intervalId);
    };
  }, []);

  const getHeaderInfo = () => {
    switch (activeDemo) {
      case 'categories':
        return { icon: PieChart, title: 'Spending Categories', subtitle: 'Track needs, wants & savings', color: '#10B981' };
      case 'goals':
        return { icon: Target, title: 'Financial Goals', subtitle: 'Track your savings progress', color: '#00A3FF' };
      case 'chat':
        return { icon: MessageCircle, title: 'AI Financial Coach', subtitle: 'Your personal AI advisor', color: '#00A3FF' };
      default:
        return { icon: PieChart, title: 'Spending Categories', subtitle: 'Track needs, wants & savings', color: '#10B981' };
    }
  };

  const headerInfo = getHeaderInfo();
  const HeaderIcon = headerInfo.icon;

  return (
    <section id="experience" className="py-28 relative overflow-hidden">
      <div className="absolute inset-0 bg-gradient-to-r from-[#00A3FF]/5 via-transparent to-[#FFD700]/5" />
      
      <div className="max-w-6xl mx-auto px-8">
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="text-center mb-14"
        >
          <span className="text-[#FFD700] text-sm font-medium mb-4 block tracking-wider uppercase">The Experience</span>
          <h2 className="text-5xl md:text-6xl font-semibold mb-5">
            See it in <span className="text-[#FFD700]">action</span>
          </h2>
          <p className="text-gray-400 text-xl max-w-2xl mx-auto">
            Beautiful, intuitive, and powered by AI. Experience the future of financial management.
          </p>
        </motion.div>

        {/* Progress Dots */}
        <div className="flex justify-center mb-10">
          <div className="flex items-center gap-5">
            {(['categories', 'goals', 'chat'] as DemoType[]).map((demo, idx) => (
              <div key={demo} className="flex items-center">
                {idx > 0 && <div className="w-16 h-px bg-gray-700 mr-5" />}
                <button
                  onClick={() => setActiveDemo(demo)}
                  className="flex items-center gap-3"
                >
                  <div 
                    className="w-5 h-5 rounded-full transition-all duration-300" 
                    style={{ 
                      backgroundColor: activeDemo === demo ? '#00A3FF' : '#4b5563', 
                      transform: activeDemo === demo ? 'scale(1.5)' : 'scale(1)',
                      boxShadow: activeDemo === demo ? '0 0 20px #00A3FF70' : 'none'
                    }} 
                  />
                </button>
              </div>
            ))}
          </div>
        </div>

        {/* Demo Content */}
        <motion.div
          key={activeDemo}
          initial={{ opacity: 0, y: 50, scale: 0.95 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={{ opacity: 0, y: -50, scale: 0.95 }}
          transition={{ duration: 0.5 }}
        >
          <div className="glass rounded-3xl p-8">
            <div className="flex items-center justify-between mb-10">
              <div className="flex items-center gap-5">
                <div 
                  className="w-16 h-16 rounded-2xl flex items-center justify-center"
                  style={{ backgroundColor: `${headerInfo.color}15`, border: `1px solid ${headerInfo.color}30` }}
                >
                  <HeaderIcon className="w-8 h-8" style={{ color: headerInfo.color }} />
                </div>
                <div>
                  <h3 className="font-semibold text-2xl">{headerInfo.title}</h3>
                  <p className="text-gray-500 text-lg">{headerInfo.subtitle}</p>
                </div>
              </div>
              {activeDemo === 'chat' && (
                <div className="flex items-center gap-3 px-4 py-2 bg-emerald/10 rounded-full">
                  <div className="w-3 h-3 rounded-full bg-emerald animate-pulse" />
                  <span className="text-emerald font-medium">Online</span>
                </div>
              )}
            </div>

            {activeDemo === 'categories' && <SpendingCategories />}
            {activeDemo === 'goals' && <FinancialGoals />}
            {activeDemo === 'chat' && <DemoChat />}
          </div>
        </motion.div>
      </div>
    </section>
  );
}
