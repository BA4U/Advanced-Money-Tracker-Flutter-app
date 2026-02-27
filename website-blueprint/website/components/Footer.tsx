'use client';

import { motion } from 'framer-motion';
import { TrendingUp, Twitter, Github, Linkedin, Mail } from 'lucide-react';
import Link from 'next/link';

export default function Footer() {
  const currentYear = new Date().getFullYear();

  const footerLinks = {
    Product: [
      { name: 'Features', href: '#features' },
      { name: 'Pricing', href: '#pricing' },
      { name: 'Blog', href: '/blog' },
    ],
    Company: [
      { name: 'About', href: '#about' },
      { name: 'Careers', href: '#' },
      { name: 'Contact', href: '#' },
    ],
    Legal: [
      { name: 'Privacy Policy', href: '#' },
      { name: 'Terms of Service', href: '#' },
      { name: 'Cookie Policy', href: '#' },
    ],
  };

  return (
    <footer className="py-16 border-t border-card-border">
      <div className="max-w-7xl mx-auto px-6">
        <div className="grid md:grid-cols-2 lg:grid-cols-5 gap-12 mb-12">
          <div className="lg:col-span-2">
            <Link href="/" className="flex items-center gap-2 mb-4">
              <div className="w-10 h-10 rounded-xl gold-gradient flex items-center justify-center">
                <TrendingUp className="w-6 h-6 text-background" />
              </div>
              <span className="text-xl font-semibold">Advanced<span className="gold-text">MT</span></span>
            </Link>
            <p className="text-gray-400 text-sm mb-6 max-w-sm">
              The premium, AI-powered financial tracker for those who demand more from your money. 
              Start your journey to financial clarity today.
            </p>
            <div className="flex gap-4">
              <motion.a
                href="#"
                whileHover={{ y: -3 }}
                className="w-10 h-10 rounded-full glass flex items-center justify-center text-gray-400 hover:text-white hover:border-azure/50 transition-all"
              >
                <Twitter className="w-4 h-4" />
              </motion.a>
              <motion.a
                href="#"
                whileHover={{ y: -3 }}
                className="w-10 h-10 rounded-full glass flex items-center justify-center text-gray-400 hover:text-white hover:border-azure/50 transition-all"
              >
                <Github className="w-4 h-4" />
              </motion.a>
              <motion.a
                href="#"
                whileHover={{ y: -3 }}
                className="w-10 h-10 rounded-full glass flex items-center justify-center text-gray-400 hover:text-white hover:border-azure/50 transition-all"
              >
                <Linkedin className="w-4 h-4" />
              </motion.a>
              <motion.a
                href="mailto:hello@advancedmoneytracker.com"
                whileHover={{ y: -3 }}
                className="w-10 h-10 rounded-full glass flex items-center justify-center text-gray-400 hover:text-white hover:border-azure/50 transition-all"
              >
                <Mail className="w-4 h-4" />
              </motion.a>
            </div>
          </div>

          {Object.entries(footerLinks).map(([title, links]) => (
            <div key={title}>
              <h4 className="font-semibold mb-4">{title}</h4>
              <ul className="space-y-3">
                {links.map((link) => (
                  <li key={link.name}>
                    {link.href.startsWith('#') || link.href.startsWith('/') ? (
                      <Link href={link.href} className="text-gray-400 text-sm hover:text-white transition-colors">
                        {link.name}
                      </Link>
                    ) : (
                      <a href={link.href} className="text-gray-400 text-sm hover:text-white transition-colors">
                        {link.name}
                      </a>
                    )}
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>

        <div className="pt-8 border-t border-card-border flex flex-col md:flex-row items-center justify-between gap-4">
          <p className="text-gray-500 text-sm">
            © {currentYear} Advanced Money Tracker. All rights reserved.
          </p>
          <p className="text-gray-500 text-sm">
            Made with ❤️ for financial freedom
          </p>
        </div>
      </div>
    </footer>
  );
}
