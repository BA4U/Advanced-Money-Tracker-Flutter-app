'use client';

import { useState } from 'react';

export default function NewsletterSignup() {
  const [email, setEmail] = useState('');
  const [submitted, setSubmitted] = useState(false);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (email) {
      setSubmitted(true);
      setEmail('');
      setTimeout(() => setSubmitted(false), 3000);
    }
  };

  if (submitted) {
    return (
      <div className="glass rounded-2xl p-8 text-center border-emerald/30">
        <p className="text-emerald font-semibold">Thanks for subscribing! Check your email for confirmation.</p>
      </div>
    );
  }

  return (
    <form onSubmit={handleSubmit} className="glass rounded-2xl p-8">
      <h3 className="text-xl font-semibold mb-4">Subscribe to Our Newsletter</h3>
      <p className="text-gray-400 mb-6">Get the latest finance tips and product updates delivered to your inbox.</p>
      <div className="flex gap-4 max-w-md mx-auto">
        <input
          type="email"
          value={email}
          onChange={(e) => setEmail(e.target.value)}
          placeholder="Enter your email"
          required
          className="flex-1 glass px-4 py-3 rounded-full outline-none focus:border-azure/50 transition-colors"
        />
        <button type="submit" className="gold-gradient px-6 py-3 rounded-full font-semibold whitespace-nowrap">
          Subscribe
        </button>
      </div>
    </form>
  );
}
