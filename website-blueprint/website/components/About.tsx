'use client';

import { motion } from 'framer-motion';
import { Heart, Target, Lightbulb } from 'lucide-react';

export default function About() {
  return (
    <section id="about" className="py-24 relative">
      <div className="max-w-7xl mx-auto px-6">
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="text-center mb-16"
        >
          <span className="text-azure text-sm font-medium mb-4 block">ABOUT US</span>
          <h2 className="text-4xl md:text-5xl font-semibold mb-6">
            Our <span className="gold-text">Mission</span>
          </h2>
        </motion.div>

        <div className="grid md:grid-cols-3 gap-8">
          {[
            {
              icon: Lightbulb,
              title: 'Vision',
              description: 'To make financial clarity accessible to everyone, regardless of their financial background.',
              color: 'azure',
            },
            {
              icon: Target,
              title: 'Mission',
              description: 'Empower users with AI-powered tools that transform complex finances into simple, actionable insights.',
              color: 'gold-start',
            },
            {
              icon: Heart,
              title: 'Values',
              description: 'Privacy first, transparency always. Your financial data belongs to you and you alone.',
              color: 'emerald',
            },
          ].map((item, index) => (
            <motion.div
              key={item.title}
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ delay: index * 0.1 }}
              className="glass card-hover p-8 rounded-2xl text-center"
            >
              <div className={`w-14 h-14 rounded-2xl bg-${item.color}/10 flex items-center justify-center mx-auto mb-6`}>
                <item.icon className={`w-7 h-7 text-${item.color}`} />
              </div>
              <h3 className="text-xl font-semibold mb-4">{item.title}</h3>
              <p className="text-gray-400 text-sm leading-relaxed">
                {item.description}
              </p>
            </motion.div>
          ))}
        </div>

        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="mt-16 glass rounded-3xl p-8 md:p-12 text-center"
        >
          <h3 className="text-2xl md:text-3xl font-semibold mb-4">
            Clarity for your <span className="gold-text">Capital</span>
          </h3>
          <p className="text-gray-400 max-w-2xl mx-auto">
            We believe everyone deserves to understand and take control of their finances. 
            Advanced Money Tracker is built with that single purpose in mind - to give you 
            the clarity you need to make smarter financial decisions.
          </p>
        </motion.div>
      </div>
    </section>
  );
}
