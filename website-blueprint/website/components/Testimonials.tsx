'use client';

import { motion } from 'framer-motion';
import { Quote, Star } from 'lucide-react';

const testimonials = [
  {
    name: 'Priya Sharma',
    role: 'Software Developer',
    image: 'PS',
    location: 'Bangalore',
    content: 'The AI voice input is amazing! I log expenses while commuting. It accurately understands Hindi-English mix. Saved ₹50,000 in 6 months!',
    rating: 5,
  },
  {
    name: 'Rahul Verma',
    role: 'Financial Analyst',
    image: 'RV',
    location: 'Mumbai',
    content: 'Best budgeting app for Indians! Tracks expenses in rupees, supports UPI payments, and the insights helped me save for my Dubai trip.',
    rating: 5,
  },
  {
    name: 'Ananya Patel',
    role: 'Startup Founder',
    image: 'AP',
    location: 'Delhi',
    content: 'As a business owner, I love the multi-currency support. Perfect for tracking international clients. The AI suggestions are incredibly smart.',
    rating: 5,
  },
  {
    name: 'Vikram Singh',
    role: 'Marketing Manager',
    image: 'VS',
    location: 'Hyderabad',
    content: 'Finally an app that understands Indian users! Groceries, EMI payments, everything categorized automatically. Game changer!',
    rating: 5,
  },
  {
    name: 'Sneha Gupta',
    role: 'Chartered Accountant',
    image: 'SG',
    location: 'Chennai',
    content: 'Recommend this to all my clients. The tax insights and expense reports save hours of work. Professional-grade analytics at fingertips.',
    rating: 5,
  },
  {
    name: 'Arjun Nair',
    role: 'Freelance Designer',
    image: 'AN',
    location: 'Kerala',
    content: 'The goal tracking feature helped me save for my MacBook in just 3 months! The animations make saving feel rewarding and fun.',
    rating: 5,
  },
  {
    name: 'Kavya Reddy',
    role: 'Product Manager',
    image: 'KR',
    location: 'Pune',
    content: 'Voice input works perfectly with my accent! Whether it is split bills with friends or tracking business expenses, everything is seamless.',
    rating: 5,
  },
  {
    name: 'Rohit Mehta',
    role: 'IT Consultant',
    image: 'RM',
    location: 'Ahmedabad',
    content: 'The security features give me peace of mind. Bank-level encryption for all my financial data. Best investment I made this year!',
    rating: 5,
  },
];

export default function Testimonials() {
  return (
    <section className="py-24 relative overflow-hidden">
      <div className="absolute inset-0 bg-gradient-to-r from-azure/5 via-transparent to-gold-start/5" />
      
      <div className="max-w-7xl mx-auto px-6">
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          className="text-center mb-16"
        >
          <span className="text-gold-start text-sm font-medium mb-4 block">TESTIMONIALS</span>
          <h2 className="text-4xl md:text-5xl font-semibold mb-6">
            Loved by <span className="gold-text">thousands</span>
          </h2>
          <p className="text-gray-400 max-w-2xl mx-auto">
            See what our Indian users have to say about transforming their financial lives.
          </p>
        </motion.div>

        <div className="overflow-hidden">
          <motion.div
            className="flex gap-6"
            animate={{
              x: [0, -50 * (testimonials.length / 2)],
            }}
            transition={{
              x: {
                repeat: Infinity,
                repeatType: "loop",
                duration: 20,
                ease: "linear",
              },
            }}
          >
            {[...testimonials, ...testimonials].map((testimonial, index) => (
              <motion.div
                key={index}
                className="glass card-hover p-6 rounded-2xl flex-shrink-0 w-80 md:w-96"
              >
                <Quote className="w-8 h-8 text-azure/20 mb-3" />
                
                <div className="flex gap-1 mb-3">
                  {[...Array(testimonial.rating)].map((_, i) => (
                    <Star key={i} className="w-4 h-4 text-yellow-400 fill-yellow-400" />
                  ))}
                </div>
                
                <p className="text-gray-300 mb-4 text-sm leading-relaxed">
                  "{testimonial.content}"
                </p>
                
                <div className="flex items-center gap-3">
                  <div className="w-10 h-10 rounded-full gold-gradient flex items-center justify-center text-background font-semibold text-sm">
                    {testimonial.image}
                  </div>
                  <div>
                    <p className="font-semibold text-sm">{testimonial.name}</p>
                    <p className="text-gray-500 text-xs">{testimonial.location}</p>
                  </div>
                </div>
              </motion.div>
            ))}
          </motion.div>
        </div>
      </div>
    </section>
  );
}
