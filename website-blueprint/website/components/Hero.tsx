'use client';

import { useState, useEffect } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { ArrowRight, Sparkles, Shield, Zap, Target, TrendingUp, Wallet, PiggyBank, Calendar, CheckCircle } from 'lucide-react';

const currencyConfig = {
  'en-IN': { symbol: '₹', locale: 'en-IN', currency: 'INR', flag: '🇮🇳', name: 'Rupees' },
  'en-US': { symbol: '$', locale: 'en-US', currency: 'USD', flag: '🇺🇸', name: 'Dollars' },
  'en-GB': { symbol: '£', locale: 'en-GB', currency: 'GBP', flag: '🇬🇧', name: 'Pounds' },
  'en-EU': { symbol: '€', locale: 'de-DE', currency: 'EUR', flag: '🇪🇺', name: 'Euros' },
  'default': { symbol: '₹', locale: 'en-IN', currency: 'INR', flag: '🇮🇳', name: 'Rupees' }
};

const goals = [
  {
    emoji: '💻',
    title: 'MacBook Pro',
    target: 259900,
    saved: 175000,
    monthsLeft: 3,
    message: "You're so close! Just 3 more months and it's yours! 🎉",
    accent: '#00A3FF',
    gradient: 'from-blue-500/20 to-cyan-500/20',
    chart: [25, 40, 35, 55, 45, 70, 60, 75, 65, 80, 70, 68],
    income: 95000,
    savedAmount: 52000
  },
  {
    emoji: '✈️',
    title: 'Japan Trip',
    target: 300000,
    saved: 120000,
    monthsLeft: 6,
    message: "Start planning! Your dream adventure awaits in 6 months! 🌸",
    accent: '#10B981',
    gradient: 'from-emerald-500/20 to-teal-500/20',
    chart: [15, 25, 30, 20, 40, 35, 45, 40, 50, 45, 55, 40],
    income: 75000,
    savedAmount: 28000
  },
  {
    emoji: '🏠',
    title: 'Emergency Fund',
    target: 500000,
    saved: 325000,
    monthsLeft: 4,
    message: "You're building incredible financial security! 4 months to go! 💪",
    accent: '#FFD700',
    gradient: 'from-yellow-500/20 to-orange-500/20',
    chart: [45, 50, 55, 60, 58, 65, 70, 68, 72, 75, 70, 65],
    income: 120000,
    savedAmount: 65000
  },
  {
    emoji: '🎁',
    title: 'Wedding Gift',
    target: 200000,
    saved: 165000,
    monthsLeft: 1,
    message: "Almost there! You'll be the best gift-giver ever! 🎁",
    accent: '#EF4444',
    gradient: 'from-red-500/20 to-pink-500/20',
    chart: [50, 60, 55, 70, 65, 80, 75, 85, 78, 90, 82, 83],
    income: 80000,
    savedAmount: 35000
  }
];

const insights = [
  { emoji: '🍔', text: 'You saved ₹1,200 on dining this month!', highlight: '₹1,200', color: 'text-emerald' },
  { emoji: '📱', text: 'Your subscription costs decreased by ₹500', highlight: '₹500', color: 'text-emerald' },
  { emoji: '🎯', text: 'You hit 3 savings goals this month!', highlight: '3 goals', color: 'text-gold-start' },
  { emoji: '📈', text: 'Your savings are 15% higher than last month!', highlight: '15%', color: 'text-emerald' },
  { emoji: '✨', text: "You're on track to reach your goals 2 months early!", highlight: '2 months', color: 'text-azure' },
];

function formatCurrency(amount: number, currency: string, locale: string) {
  return new Intl.NumberFormat(locale, {
    style: 'currency',
    currency: currency,
    maximumFractionDigits: 0,
  }).format(amount);
}

export default function Hero() {
  const [currency, setCurrency] = useState(currencyConfig['default']);
  const [goalIndex, setGoalIndex] = useState(0);
  const [insightIndex, setInsightIndex] = useState(0);

  useEffect(() => {
    const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    const hour = new Date().getHours();
    
    let detectedCurrency = currencyConfig['en-IN']; // Default to India
    
    if (timezone.includes('India') || timezone.includes('Kolkata') || timezone.includes('Asia/Kolkata')) {
      detectedCurrency = currencyConfig['en-IN'];
    } else if (timezone.includes('America') || timezone.includes('US')) {
      detectedCurrency = currencyConfig['en-US'];
    } else if (timezone.includes('London') || timezone.includes('Britain')) {
      detectedCurrency = currencyConfig['en-GB'];
    } else if (timezone.includes('Europe') || timezone.includes('Berlin') || timezone.includes('Paris')) {
      detectedCurrency = currencyConfig['en-EU'];
    }
    
    setCurrency(detectedCurrency);
  }, []);

  useEffect(() => {
    const goalTimer = setInterval(() => {
      setGoalIndex((prev) => (prev + 1) % goals.length);
    }, 6000);
    return () => clearInterval(goalTimer);
  }, []);

  useEffect(() => {
    const insightTimer = setInterval(() => {
      setInsightIndex((prev) => (prev + 1) % insights.length);
    }, 8000);
    return () => clearInterval(insightTimer);
  }, []);

  const currentGoal = goals[goalIndex];
  const currentInsight = insights[insightIndex];
  const progressPercent = Math.round((currentGoal.saved / currentGoal.target) * 100);

  return (
    <section className="min-h-screen pt-20 pb-16 relative overflow-hidden">
      <div className="absolute inset-0 bg-gradient-to-b from-azure/5 via-transparent to-transparent" />
      
      <div className="absolute top-0 left-1/4 w-[600px] h-[600px] bg-azure/10 rounded-full blur-[120px]" />
      <div className="absolute bottom-0 right-1/4 w-[500px] h-[500px] bg-gold-start/10 rounded-full blur-[100px]" />

      <div className="max-w-7xl mx-auto px-6">
        <div className="text-center mb-6">
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6, ease: [0.22, 1, 0.36, 1] }}
            className="inline-flex items-center gap-2 glass px-4 py-2 rounded-full mb-6"
          >
            <Sparkles className="w-4 h-4 text-gold-start animate-pulse" />
            <span className="text-sm text-gray-300">AI-Powered Financial Intelligence</span>
            <span className="ml-2">{currency.flag}</span>
          </motion.div>

          <motion.h1
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6, delay: 0.1, ease: [0.22, 1, 0.36, 1] }}
            className="text-5xl md:text-7xl font-light mb-6 leading-tight"
          >
            Clarity for your <br />
            <span className="gold-text font-semibold">Capital</span>
          </motion.h1>

          <motion.p
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6, delay: 0.2, ease: [0.22, 1, 0.36, 1] }}
            className="text-xl text-gray-400 max-w-2xl mx-auto mb-8"
          >
            The premium, AI-powered financial tracker for those who demand more from their money. 
            Smart budgeting, intelligent insights, total control.
          </motion.p>

          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6, delay: 0.3, ease: [0.22, 1, 0.36, 1] }}
            className="flex flex-col sm:flex-row items-center justify-center gap-4"
          >
            <button 
              onClick={() => document.getElementById('pricing')?.scrollIntoView({ behavior: 'smooth' })}
              className="gold-gradient px-8 py-4 rounded-full text-lg font-semibold transition-all animate-pulse-glow flex items-center gap-2"
            >
              Get Started Free
              <ArrowRight className="w-5 h-5" />
            </button>
            <button 
              onClick={() => document.getElementById('features')?.scrollIntoView({ behavior: 'smooth' })}
              className="glass px-8 py-4 rounded-full text-lg font-medium transition-all hover:bg-white/5 flex items-center gap-2"
            >
              Explore Features
            </button>
          </motion.div>

          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            transition={{ duration: 0.6, delay: 0.5 }}
            className="flex items-center justify-center gap-8 mt-6 text-sm text-gray-500"
          >
            <div className="flex items-center gap-2">
              <Shield className="w-4 h-4" />
              <span>Bank-Level Security</span>
            </div>
            <div className="flex items-center gap-2">
              <Zap className="w-4 h-4" />
              <span>Free Forever Plan</span>
            </div>
          </motion.div>
        </div>

        {/* UNIFIED DASHBOARD - Single cohesive card */}
        <motion.div
          initial={{ opacity: 0, y: 30 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.8, delay: 0.4, ease: [0.22, 1, 0.36, 1] }}
          className="max-w-5xl mx-auto"
        >
          <AnimatePresence mode="wait">
            <motion.div
              key={goalIndex}
              initial={{ opacity: 0, scale: 0.98 }}
              animate={{ opacity: 1, scale: 1 }}
              exit={{ opacity: 0, scale: 0.98 }}
              transition={{ duration: 0.5, ease: [0.22, 1, 0.36, 1] }}
              className="glass rounded-[2rem] p-1"
            >
              <div className={`relative bg-gradient-to-br ${currentGoal.gradient} rounded-[calc(2rem-4px)] p-8 overflow-hidden`}>
                {/* Background glow */}
                <div 
                  className="absolute top-0 right-0 w-96 h-96 rounded-full blur-3xl opacity-30"
                  style={{ background: currentGoal.accent }}
                />
                
                <div className="relative z-10 grid md:grid-cols-2 gap-8 items-center">
                  {/* Left - Goal Details */}
                  <div className="space-y-6">
                    <div className="flex items-center gap-4">
                      <motion.div 
                        key={currentGoal.emoji}
                        initial={{ scale: 0, rotate: -180 }}
                        animate={{ scale: 1, rotate: 0 }}
                        transition={{ type: "spring", stiffness: 200, damping: 15 }}
                        className="w-16 h-16 rounded-2xl bg-white/10 backdrop-blur-xl flex items-center justify-center text-3xl"
                      >
                        {currentGoal.emoji}
                      </motion.div>
                      <div>
                        <p className="text-white/60 text-sm">You're saving for</p>
                        <h3 className="text-3xl font-semibold text-white">{currentGoal.title}</h3>
                      </div>
                    </div>

                    {/* Progress */}
                    <div className="space-y-3">
                      <div className="flex justify-between text-sm">
                        <span className="text-white/60">Saved</span>
                        <span className="text-white/60">Goal</span>
                      </div>
                      <div className="h-3 bg-white/10 rounded-full overflow-hidden">
                        <motion.div 
                          initial={{ width: 0 }}
                          animate={{ width: `${progressPercent}%` }}
                          transition={{ duration: 1, delay: 0.3, ease: [0.22, 1, 0.36, 1] }}
                          className="h-full rounded-full"
                          style={{ 
                            background: `linear-gradient(90deg, ${currentGoal.accent}, ${currentGoal.accent}88)`
                          }}
                        />
                      </div>
                      <div className="flex justify-between items-center">
                        <p className="text-2xl font-bold text-white">
                          {formatCurrency(currentGoal.saved, currency.currency, currency.locale)}
                        </p>
                        <p className="text-white/60">
                          of {formatCurrency(currentGoal.target, currency.currency, currency.locale)}
                        </p>
                      </div>
                    </div>

                    {/* Progress Badge */}
                    <motion.div 
                      initial={{ opacity: 0, y: 10 }}
                      animate={{ opacity: 1, y: 0 }}
                      transition={{ delay: 0.5 }}
                      className="inline-flex items-center gap-2 px-4 py-2 rounded-full bg-white/10 backdrop-blur-xl"
                    >
                      <CheckCircle className="w-5 h-5" style={{ color: currentGoal.accent }} />
                      <span className="text-white font-medium">{progressPercent}% complete</span>
                      <span className="text-white/60">• {currentGoal.monthsLeft} months left</span>
                    </motion.div>

                    {/* Message */}
                    <motion.p 
                      key={currentGoal.message}
                      initial={{ opacity: 0 }}
                      animate={{ opacity: 1 }}
                      transition={{ delay: 0.3 }}
                      className="text-lg text-white/80"
                    >
                      {currentGoal.message}
                    </motion.p>
                  </div>

                  {/* Right - Visual */}
                  <div className="relative">
                    <motion.div
                      animate={{ 
                        y: [0, -10, 0],
                        rotateX: [0, 3, 0],
                      }}
                      transition={{ 
                        duration: 4, 
                        repeat: Infinity, 
                        ease: "easeInOut" 
                      }}
                      className="relative"
                    >
                      {/* Main visual card */}
                      <div className="glass rounded-3xl p-6 backdrop-blur-xl">
                        <div className="flex items-center justify-between mb-6">
                          <div className="flex items-center gap-3">
                            <div className="w-12 h-12 rounded-xl bg-white/10 flex items-center justify-center">
                              <Wallet className="w-6 h-6 text-white" />
                            </div>
                            <div>
                              <p className="text-white/60 text-xs">Total Savings</p>
                              <p className="text-2xl font-bold text-white">
                                {formatCurrency(currentGoal.saved, currency.currency, currency.locale)}
                              </p>
                            </div>
                          </div>
                          <div className="text-emerald text-sm font-medium">+12.5%</div>
                        </div>

                        {/* Mini chart visualization */}
                        <div className="flex items-end gap-1 h-20 mb-4">
                          {currentGoal.chart.map((h, i) => (
                            <motion.div
                              key={i}
                              initial={{ height: 0 }}
                              animate={{ height: `${h}%` }}
                              transition={{ duration: 0.5, delay: 0.1 * i }}
                              className="flex-1 rounded-sm"
                              style={{ 
                                background: `linear-gradient(to top, ${currentGoal.accent}, ${currentGoal.accent}50)`
                              }}
                            />
                          ))}
                        </div>

                        {/* Stats row */}
                        <div className="grid grid-cols-2 gap-3">
                          <div className="glass rounded-xl p-3">
                            <div className="flex items-center gap-2 mb-1">
                              <TrendingUp className="w-4 h-4 text-emerald" />
                              <span className="text-white/60 text-xs">Monthly Income</span>
                            </div>
                            <p className="text-white font-semibold">₹{currentGoal.income.toLocaleString('en-IN')}</p>
                          </div>
                          <div className="glass rounded-xl p-3">
                            <div className="flex items-center gap-2 mb-1">
                              <PiggyBank className="w-4 h-4 text-soft-red" />
                              <span className="text-white/60 text-xs">This Month</span>
                            </div>
                            <p className="text-white font-semibold">₹{currentGoal.savedAmount.toLocaleString('en-IN')}</p>
                          </div>
                        </div>
                      </div>

                      {/* Floating badge */}
                      <motion.div 
                        initial={{ opacity: 0, scale: 0.8 }}
                        animate={{ opacity: 1, scale: 1 }}
                        transition={{ delay: 0.6 }}
                        className="absolute -bottom-4 -right-4 glass px-4 py-3 rounded-2xl backdrop-blur-xl"
                      >
                        <div className="flex items-center gap-2">
                          <Target className="w-5 h-5" style={{ color: currentGoal.accent }} />
                          <div>
                            <p className="text-white/60 text-xs">by {currentGoal.monthsLeft} months</p>
                            <p className="text-white font-semibold text-sm">On Track!</p>
                          </div>
                        </div>
                      </motion.div>
                    </motion.div>
                  </div>
                </div>
              </div>
            </motion.div>
          </AnimatePresence>

          {/* Dots indicator */}
          <div className="flex justify-center gap-2 mt-6">
            {goals.map((goal, i) => (
              <button
                key={i}
                onClick={() => setGoalIndex(i)}
                className="h-2 rounded-full transition-all duration-300"
                style={{
                  width: i === goalIndex ? '32px' : '8px',
                  background: i === goalIndex ? goal.accent : 'rgba(255,255,255,0.2)'
                }}
              />
            ))}
          </div>
        </motion.div>

        {/* Smart Insight Banner */}
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.6, delay: 0.7, ease: [0.22, 1, 0.36, 1] }}
          className="max-w-2xl mx-auto mt-8"
        >
          <AnimatePresence mode="wait">
            <motion.div
              key={insightIndex}
              initial={{ opacity: 0, y: 10 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: -10 }}
              transition={{ duration: 0.4 }}
              className="glass rounded-2xl p-5 text-center"
            >
              <div className="flex items-center justify-center gap-3 flex-wrap">
                <span className="text-2xl">{currentInsight.emoji}</span>
                <p className="text-lg">
                  <span className="text-gray-400">{currentInsight.text.split(currentInsight.highlight)[0]}</span>
                  <span className={`font-semibold ${currentInsight.color}`}>{currentInsight.highlight}</span>
                  <span className="text-gray-400">{currentInsight.text.split(currentInsight.highlight)[1]}</span>
                </p>
              </div>
            </motion.div>
          </AnimatePresence>
        </motion.div>

        {/* Stats Row */}
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.6, delay: 0.8, ease: [0.22, 1, 0.36, 1] }}
          className="grid md:grid-cols-3 gap-4 mt-10 max-w-3xl mx-auto"
        >
          {[
            { icon: TrendingUp, label: 'Money Saved', value: '₹52,000/mo' },
            { icon: Target, label: 'Goals Hit', value: '8 this year' },
            { icon: Zap, label: 'Time Saved', value: '3 hrs/week' },
          ].map((stat, i) => (
            <div key={i} className="glass p-5 rounded-xl text-center hover:scale-105 transition-transform duration-300">
              <stat.icon className="w-7 h-7 text-azure mx-auto mb-2" />
              <p className="text-lg font-semibold">{stat.value}</p>
              <p className="text-gray-400 text-sm">{stat.label}</p>
            </div>
          ))}
        </motion.div>
      </div>
    </section>
  );
}
