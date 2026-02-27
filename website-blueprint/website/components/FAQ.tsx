'use client';

import { useState } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { Plus, Minus } from 'lucide-react';

const faqs = [
  {
    question: 'Is Advanced Money Tracker free to use?',
    answer: 'Yes! Our Free Forever plan includes smart voice input, multi-currency support, export to PDF/CSV, AI insights, and more. You can use all core features without paying anything.',
  },
  {
    question: 'How secure is my financial data?',
    answer: 'We use bank-level 256-bit encryption to protect your data. Your financial information is encrypted at rest and in transit. We never sell your data to third parties.',
  },
  {
    question: 'Can I use it on multiple devices?',
    answer: 'Yes! Your data syncs across all your devices. Start tracking on your phone, check your finances on your computer - everything stays in sync.',
  },
  {
    question: 'Does it support multiple currencies?',
    answer: 'Absolutely! We support 150+ currencies with real-time exchange rates. You can track expenses in multiple currencies and see everything converted to your base currency.',
  },
  {
    question: 'How does AI voice input work?',
    answer: 'Simply tell the app what you spent - like "Spent 50 bucks on sushi" - and our AI will automatically categorize it, log the amount, and add it to your records. No typing needed!',
  },
  {
    question: 'Can I export my data?',
    answer: 'Yes! Export your financial data to PDF reports or CSV files for deeper analysis or to share with your accountant.',
  },
];

export default function FAQ() {
  const [openIndex, setOpenIndex] = useState<number | null>(0);

  return (
    <section id="faq" className="py-24 relative">
      <div className="absolute inset-0 bg-gradient-to-b from-azure/5 via-transparent to-transparent" />
      
      <div className="max-w-3xl mx-auto px-6">
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="text-center mb-16"
        >
          <span className="text-azure text-sm font-medium mb-4 block">FAQ</span>
          <h2 className="text-4xl md:text-5xl font-semibold mb-6">
            Frequently Asked <span className="gold-text">Questions</span>
          </h2>
          <p className="text-gray-400">
            Everything you need to know about Advanced Money Tracker.
          </p>
        </motion.div>

        <div className="space-y-4">
          {faqs.map((faq, index) => (
            <motion.div
              key={index}
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ delay: index * 0.1 }}
              className="glass rounded-xl overflow-hidden"
            >
              <button
                onClick={() => setOpenIndex(openIndex === index ? null : index)}
                className="w-full p-5 flex items-center justify-between text-left"
              >
                <span className="font-medium pr-4">{faq.question}</span>
                {openIndex === index ? (
                  <Minus className="w-5 h-5 text-azure flex-shrink-0" />
                ) : (
                  <Plus className="w-5 h-5 text-gray-500 flex-shrink-0" />
                )}
              </button>
              <AnimatePresence>
                {openIndex === index && (
                  <motion.div
                    initial={{ height: 0, opacity: 0 }}
                    animate={{ height: 'auto', opacity: 1 }}
                    exit={{ height: 0, opacity: 0 }}
                    className="overflow-hidden"
                  >
                    <p className="px-5 pb-5 text-gray-400 text-sm leading-relaxed">
                      {faq.answer}
                    </p>
                  </motion.div>
                )}
              </AnimatePresence>
            </motion.div>
          ))}
        </div>
      </div>
    </section>
  );
}
