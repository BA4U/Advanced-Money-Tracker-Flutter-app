'use client';

import { motion } from 'framer-motion';
import { Heart, Target, Lightbulb, Code, Rocket } from 'lucide-react';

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
          <span className="text-amber-500 text-sm font-medium mb-4 block">ABOUT US</span>
          <h2 className="text-4xl md:text-5xl font-semibold mb-6">
            Our <span className="text-amber-400">Mission</span>
          </h2>
        </motion.div>

        <div className="grid md:grid-cols-3 gap-8 mb-16">
          {[
            {
              icon: Lightbulb,
              title: 'Vision',
              description: 'To make financial clarity accessible to everyone, regardless of their financial background.',
              color: 'amber-500',
            },
            {
              icon: Target,
              title: 'Mission',
              description: 'Empower users with AI-powered tools that transform complex finances into simple, actionable insights.',
              color: 'amber-400',
            },
            {
              icon: Heart,
              title: 'Values',
              description: 'Privacy first, transparency always. Your financial data belongs to you and you alone.',
              color: 'emerald-500',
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

        {/* Anuj's Story */}
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="mt-16 glass rounded-3xl p-8 md:p-12"
        >
          <div className="flex items-center gap-3 mb-6">
            <Code className="w-6 h-6 text-amber-400" />
            <h3 className="text-2xl md:text-3xl font-semibold">
              Meet the <span className="text-amber-400">Developer</span>
            </h3>
          </div>
          
          <div className="grid md:grid-cols-2 gap-8 items-center">
            <div>
              <p className="text-gray-300 leading-relaxed mb-4">
                Advanced Money Tracker was born out of a personal need. I&apos;m <strong className="text-white">Anuj</strong>, 
                the sole developer behind this project, on a journey toward financial clarity.
              </p>
              <p className="text-gray-300 leading-relaxed mb-4">
                Like many of us, I watched my father struggle to manage finances — tracking expenses across multiple 
                notebooks, missing bill payments, and never having a clear picture of where money was going. 
                I decided to build something that could help him — and others in the same situation.
              </p>
              <p className="text-gray-300 leading-relaxed">
                This isn&apos;t just an app. It&apos;s my contribution to helping families take control of their 
                financial future. Every feature is designed with one goal: <strong className="text-amber-400">simplicity</strong>. 
                Because financial management shouldn&apos;t be complicated.
              </p>
            </div>
            
            <div className="flex flex-col items-center justify-center">
              <div className="w-32 h-32 rounded-full bg-gradient-to-br from-amber-400 to-orange-500 flex items-center justify-center mb-4">
                <span className="text-4xl font-bold text-background">A</span>
              </div>
              <h4 className="text-xl font-semibold text-white">Anuj</h4>
              <p className="text-gray-400 text-sm">Founder & Developer</p>
              <div className="flex items-center gap-2 mt-4 text-amber-400 text-sm">
                <Rocket className="w-4 h-4" />
                <span>Building with purpose</span>
              </div>
            </div>
          </div>
        </motion.div>

        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="mt-16 glass rounded-3xl p-8 md:p-12 text-center"
        >
          <h3 className="text-2xl md:text-3xl font-semibold mb-4">
            Clarity for your <span className="text-amber-400">Capital</span>
          </h3>
          <p className="text-gray-400 max-w-2xl mx-auto">
            We believe everyone deserves to understand and take control of their finances. 
            Advanced Money Tracker is built with that single purpose in mind — to give you 
            the clarity you need to make smarter financial decisions.
          </p>
        </motion.div>
      </div>
    </section>
  );
}
