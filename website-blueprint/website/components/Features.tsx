'use client';

import { motion } from 'framer-motion';
import { MessageSquare, TrendingUp, PieChart, Shield, Mic, Globe } from 'lucide-react';

const features = [
  {
    icon: MessageSquare,
    title: 'AI Financial Coach',
    description: '24/7 intelligent insights without the noise. Get personalized advice on saving, budgeting, and investing.',
    bgClass: 'bg-azure/10',
    borderClass: 'border-azure/20',
    iconClass: 'text-azure',
  },
  {
    icon: TrendingUp,
    title: 'Real-Time Tracking',
    description: 'Sophisticated budgeting with visual clarity. See where every dollar goes as it happens.',
    bgClass: 'bg-emerald/10',
    borderClass: 'border-emerald/20',
    iconClass: 'text-emerald',
  },
  {
    icon: PieChart,
    title: 'Powerful Analytics',
    description: 'Spline graphs and donut charts that tell a story. Understand your spending patterns at a glance.',
    bgClass: 'bg-yellow-400/10',
    borderClass: 'border-yellow-400/20',
    iconClass: 'text-yellow-400',
  },
  {
    icon: Shield,
    title: 'Safe & Private',
    description: 'Your data, your rules. Bank-level encryption ensures your financial information stays secure.',
    bgClass: 'bg-red-500/10',
    borderClass: 'border-red-500/20',
    iconClass: 'text-red-500',
  },
  {
    icon: Mic,
    title: 'Smart Voice Input',
    description: 'Just say "Spent 50 bucks on sushi" and let AI categorize and log it instantly.',
    bgClass: 'bg-azure/10',
    borderClass: 'border-azure/20',
    iconClass: 'text-azure',
  },
  {
    icon: Globe,
    title: 'Global Access',
    description: 'Multi-currency support with localized insights. Track finances in dollars, euros, pounds, and more.',
    bgClass: 'bg-emerald/10',
    borderClass: 'border-emerald/20',
    iconClass: 'text-emerald',
  },
];

export default function Features() {
  return (
    <section id="features" className="py-24 relative">
      <div className="absolute inset-0 bg-gradient-to-b from-transparent via-azure/5 to-transparent" />
      
      <div className="max-w-7xl mx-auto px-6">
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="text-center mb-16"
        >
          <span className="text-azure text-sm font-medium mb-4 block">POWERFUL FEATURES</span>
          <h2 className="text-4xl md:text-5xl font-semibold mb-6">
            Everything you need to <span className="gold-text">master</span> your money
          </h2>
          <p className="text-gray-400 max-w-2xl mx-auto">
            Advanced tools designed for modern finance. Track, analyze, and optimize your wealth with AI-powered intelligence.
          </p>
        </motion.div>

        <div className="grid md:grid-cols-2 lg:grid-cols-3 gap-6">
          {features.map((feature, index) => (
            <motion.div
              key={feature.title}
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ delay: index * 0.1 }}
              className="glass card-hover p-6 rounded-2xl cursor-pointer group"
            >
              <div className={`w-12 h-12 rounded-xl ${feature.bgClass} border ${feature.borderClass} flex items-center justify-center mb-4 group-hover:bg-azure/20 transition-colors`}>
                <feature.icon className={`w-6 h-6 ${feature.iconClass}`} />
              </div>
              <h3 className="text-xl font-semibold mb-3">{feature.title}</h3>
              <p className="text-gray-400 text-sm leading-relaxed">
                {feature.description}
              </p>
            </motion.div>
          ))}
        </div>
      </div>
    </section>
  );
}
