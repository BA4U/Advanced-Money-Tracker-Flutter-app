'use client';

import { motion } from 'framer-motion';
import { Check, Star, Clock } from 'lucide-react';

const plans = [
  {
    name: 'Free Forever',
    price: '$0',
    description: 'Perfect for getting started',
    features: [
      'Basic expense tracking',
      'Smart voice input',
      'Multi-currency support',
      'Export to PDF/CSV',
      'Monthly summaries',
      'Category budgets',
      'AI insights',
      'Dark mode UI',
    ],
    cta: 'Get Started Free',
    popular: false,
  },
  {
    name: 'Pro',
    price: '$9.99',
    period: '/month',
    description: 'For serious financial minds',
    features: [
      'Everything in Free',
      'AI Financial Coach',
      'Advanced analytics',
      'Priority support',
      'Custom categories',
      'Receipt scanning',
      'Financial goals',
    ],
    cta: 'Join Waitlist',
    popular: true,
  },
];

export default function Pricing() {
  return (
    <section id="pricing" className="py-24 relative">
      <div className="absolute inset-0 bg-gradient-to-b from-transparent via-gold-start/5 to-transparent" />

      <div className="max-w-7xl mx-auto px-6">
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="text-center mb-16"
        >
          <span className="text-gold-start text-sm font-medium mb-4 block">PRICING</span>
          <h2 className="text-4xl md:text-5xl font-semibold mb-6">
            Start <span className="gold-text">free</span>, upgrade when ready
          </h2>
          <p className="text-gray-400 max-w-2xl mx-auto">
            No credit card required. No hidden fees. Your financial journey starts here.
          </p>
        </motion.div>

        <div className="grid md:grid-cols-2 gap-8 max-w-4xl mx-auto">
          {plans.map((plan, index) => (
            <motion.div
              key={plan.name}
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ delay: index * 0.1 }}
              className={`glass rounded-3xl p-8 relative ${plan.popular ? 'border-azure/50 azure-glow' : ''
                }`}
            >
              {plan.popular && (
                <div className="absolute -top-4 left-1/2 -translate-x-1/2 flex items-center gap-1 glass px-4 py-1.5 rounded-full">
                  <Star className="w-3 h-3 text-gold-start fill-gold-start" />
                  <span className="text-xs font-medium text-gold-start">Most Popular</span>
                </div>
              )}

              <div className="text-center mb-8">
                <h3 className="text-xl font-semibold mb-2">{plan.name}</h3>
                <div className="flex items-baseline justify-center gap-1">
                  <span className="text-4xl font-bold">{plan.price}</span>
                  {plan.period && (
                    <span className="text-gray-500 text-sm">{plan.period}</span>
                  )}
                </div>
                <p className="text-gray-400 text-sm mt-2">{plan.description}</p>
              </div>

              <ul className="space-y-4 mb-8">
                {plan.features.map((feature) => (
                  <li key={feature} className="flex items-center gap-3 text-sm">
                    <div className={`w-5 h-5 rounded-full flex items-center justify-center ${plan.popular ? 'bg-azure/20' : 'bg-emerald/20'
                      }`}>
                      <Check className={`w-3 h-3 ${plan.popular ? 'text-azure' : 'text-emerald'}`} />
                    </div>
                    <span className="text-gray-300">{feature}</span>
                  </li>
                ))}
              </ul>

              <button
                onClick={() => window.location.href = 'https://advanced-money-tracker.web.app/signup'}
                className={`w-full py-4 rounded-full font-semibold transition-all ${plan.popular
                    ? 'gold-gradient animate-pulse-glow'
                    : 'glass hover:bg-white/5'
                  }`}
              >
                {plan.cta}
              </button>
            </motion.div>
          ))}
        </div>

        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="text-center mt-12 flex items-center justify-center gap-2 text-gray-500"
        >
          <Clock className="w-4 h-4" />
          <span className="text-sm">Pro features coming soon. Join the waitlist for early access.</span>
        </motion.div>
      </div>
    </section>
  );
}
