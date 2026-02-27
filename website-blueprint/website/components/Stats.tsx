'use client';

import { motion } from 'framer-motion';
import { Users, Globe, TrendingUp, Shield } from 'lucide-react';

const stats = [
  {
    icon: Users,
    value: '50,000+',
    label: 'Active Users',
    bgClass: 'bg-azure/10',
    borderClass: 'border-azure/20',
    iconClass: 'text-azure',
  },
  {
    icon: Globe,
    value: '150+',
    label: 'Countries Supported',
    bgClass: 'bg-emerald/10',
    borderClass: 'border-emerald/20',
    iconClass: 'text-emerald',
  },
  {
    icon: TrendingUp,
    value: '$10M+',
    label: 'Transactions Tracked',
    bgClass: 'bg-yellow-400/10',
    borderClass: 'border-yellow-400/20',
    iconClass: 'text-yellow-400',
  },
  {
    icon: Shield,
    value: '256-bit',
    label: 'Bank-Level Encryption',
    bgClass: 'bg-azure/10',
    borderClass: 'border-azure/20',
    iconClass: 'text-azure',
  },
];

export default function Stats() {
  return (
    <section className="py-20 relative">
      <div className="max-w-7xl mx-auto px-6">
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="glass rounded-3xl p-12"
        >
          <div className="grid md:grid-cols-4 gap-8">
            {stats.map((stat, index) => (
              <motion.div
                key={stat.label}
                initial={{ opacity: 0, scale: 0.9 }}
                whileInView={{ opacity: 1, scale: 1 }}
                viewport={{ once: true }}
                transition={{ delay: index * 0.1 }}
                className="text-center"
              >
                <div className={`w-16 h-16 rounded-2xl ${stat.bgClass} border ${stat.borderClass} flex items-center justify-center mx-auto mb-4`}>
                  <stat.icon className={`w-8 h-8 ${stat.iconClass}`} />
                </div>
                <p className="text-3xl md:text-4xl font-bold mb-2">{stat.value}</p>
                <p className="text-gray-400 text-sm">{stat.label}</p>
              </motion.div>
            ))}
          </div>
        </motion.div>
      </div>
    </section>
  );
}
