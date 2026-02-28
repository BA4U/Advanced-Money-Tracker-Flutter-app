'use client';

import { TrendingUp } from 'lucide-react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';

export default function PrivacyPolicy() {
  const currentYear = new Date().getFullYear();

  return (
    <div className="min-h-screen bg-background">
      {/* Header */}
      <header className="border-b border-card-border">
        <div className="max-w-4xl mx-auto px-6 py-4">
          <Link href="/" className="flex items-center gap-2">
            <div className="w-10 h-10 rounded-xl bg-gradient-to-r from-amber-400 to-orange-500 flex items-center justify-center">
              <TrendingUp className="w-6 h-6 text-background" />
            </div>
            <span className="text-xl font-semibold">Advanced<span className="text-amber-400">MT</span></span>
          </Link>
        </div>
      </header>

      {/* Content */}
      <main className="max-w-4xl mx-auto px-6 py-12">
        <h1 className="text-4xl font-bold mb-8">Privacy Policy</h1>
        <p className="text-gray-400 mb-8">Last updated: February {currentYear}</p>

        <div className="prose prose-invert max-w-none space-y-8">
          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">1. Introduction</h2>
            <p className="text-gray-300">
              At Advanced Money Tracker, we value your privacy and are committed to protecting your personal information. 
              This Privacy Policy explains how we collect, use, disclose, and safeguard your information when you use our 
              web application.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">2. Information We Collect</h2>
            <p className="text-gray-300 mb-4">We collect the following types of information:</p>
            <ul className="list-disc list-inside text-gray-300 space-y-2 ml-4">
              <li><strong className="text-white">Personal Information:</strong> Name, email address, and profile picture when you sign up</li>
              <li><strong className="text-white">Financial Data:</strong> Transactions, budgets, goals, loans, and other financial information you enter</li>
              <li><strong className="text-white">Usage Data:</strong> How you interact with our application</li>
              <li><strong className="text-white">Device Information:</strong> Browser type, device type, and operating system</li>
            </ul>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">3. How We Use Your Information</h2>
            <p className="text-gray-300 mb-4">We use your information to:</p>
            <ul className="list-disc list-inside text-gray-300 space-y-2 ml-4">
              <li>Provide and maintain our services</li>
              <li>Track your financial transactions and goals</li>
              <li>Send you important updates and notifications</li>
              <li>Improve our services and user experience</li>
              <li>Comply with legal obligations</li>
            </ul>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">4. Data Storage & Security</h2>
            <p className="text-gray-300">
              Your financial data is stored securely using Firebase (Google Cloud Platform). We implement appropriate 
              technical and organizational security measures to protect your personal information. All data is encrypted 
              in transit and at rest. You retain full ownership of your data and can request deletion at any time.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">5. Data Sharing</h2>
            <p className="text-gray-300">
              We do <strong className="text-white">NOT</strong> sell your personal or financial information to third parties. 
              We may share your information only in the following circumstances:
            </p>
            <ul className="list-disc list-inside text-gray-300 space-y-2 ml-4 mt-4">
              <li>With your explicit consent</li>
              <li>With service providers who help us operate our application (e.g., Firebase for hosting)</li>
              <li>When required by law or to protect our rights</li>
            </ul>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">6. Your Rights</h2>
            <p className="text-gray-300 mb-4">You have the right to:</p>
            <ul className="list-disc list-inside text-gray-300 space-y-2 ml-4">
              <li>Access your personal data</li>
              <li>Correct inaccurate data</li>
              <li>Request deletion of your data (&quot;Right to be Forgotten&quot;)</li>
              <li>Export your data in a portable format</li>
              <li>Opt-out of non-essential communications</li>
            </ul>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">7. Cookies & Tracking</h2>
            <p className="text-gray-300">
              We use minimal cookies for essential functionality only. We do not use third-party tracking or 
              advertising cookies. Any cookies used are solely for authentication and session management.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">8. Children&apos;s Privacy</h2>
            <p className="text-gray-300">
              Our service is not intended for children under 13. We do not knowingly collect personal information 
              from children under 13. If you become aware that a child has provided us with personal information, 
              please contact us.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">9. Changes to This Policy</h2>
            <p className="text-gray-300">
              We may update this Privacy Policy from time to time. We will notify you of any material changes 
              by posting the new policy on this page and updating the &quot;Last updated&quot; date.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">10. Contact Us</h2>
            <p className="text-gray-300">
              If you have any questions about this Privacy Policy, please contact us at:{' '}
              <a href="mailto:hello@advancedmoneytracker.com" className="text-amber-400 hover:underline">
                hello@advancedmoneytracker.com
              </a>
            </p>
          </section>
        </div>
      </main>

      {/* Footer */}
      <footer className="border-t border-card-border py-8 mt-12">
        <div className="max-w-4xl mx-auto px-6 flex flex-col md:flex-row justify-between items-center gap-4">
          <p className="text-gray-500 text-sm">
            © {currentYear} Advanced Money Tracker. All rights reserved.
          </p>
          <div className="flex gap-6 text-sm">
            <Link href="/privacy" className="text-gray-400 hover:text-white">Privacy Policy</Link>
            <Link href="/terms" className="text-gray-400 hover:text-white">Terms of Service</Link>
          </div>
        </div>
      </footer>
    </div>
  );
}
