'use client';

import { TrendingUp } from 'lucide-react';
import Link from 'next/link';

export default function TermsOfService() {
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
        <h1 className="text-4xl font-bold mb-8">Terms of Service</h1>
        <p className="text-gray-400 mb-8">Last updated: February {currentYear}</p>

        <div className="prose prose-invert max-w-none space-y-8">
          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">1. Acceptance of Terms</h2>
            <p className="text-gray-300">
              By accessing and using Advanced Money Tracker (&quot;we,&quot; &quot;our,&quot; or &quot;us&quot;), you accept and agree to be bound 
              by the terms and provisions of this agreement. If you do not agree to these terms, please do not use our service.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">2. Description of Service</h2>
            <p className="text-gray-300">
              Advanced Money Tracker is a web-based financial management tool that helps users track transactions, 
              manage budgets, set financial goals, and monitor loans. The service is provided via our web application 
              at advanced-money-tracker.web.app.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">3. User Accounts</h2>
            <p className="text-gray-300 mb-4">When you create an account, you agree to:</p>
            <ul className="list-disc list-inside text-gray-300 space-y-2 ml-4">
              <li>Provide accurate and complete registration information</li>
              <li>Maintain the security of your account credentials</li>
              <li>Promptly update any changes to your information</li>
              <li>Accept responsibility for all activities under your account</li>
              <li>Notify us immediately of any unauthorized access</li>
            </ul>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">4. User Conduct</h2>
            <p className="text-gray-300 mb-4">You agree NOT to:</p>
            <ul className="list-disc list-inside text-gray-300 space-y-2 ml-4">
              <li>Use the service for any unlawful purpose</li>
              <li>Attempt to gain unauthorized access to any part of the service</li>
              <li>Introduce viruses, malware, or other harmful code</li>
              <li>Interfere with the proper operation of the service</li>
              <li>Attempt to reverse engineer or decompile the application</li>
              <li>Use the service to store or transmit defamatory, obscene, or offensive content</li>
            </ul>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">5. Intellectual Property</h2>
            <p className="text-gray-300">
              The Advanced Money Tracker application, including its design, code, graphics, logos, and all content, 
              is the intellectual property of the developer. You may not copy, modify, distribute, sell, or lease 
              any part of our service without prior written permission.
            </p>
            <p className="text-gray-300 mt-4">
              You retain ownership of all data you input into the service. By using our service, you grant us 
              a limited license to use your data solely to provide our services to you.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">6. Disclaimer of Warranties</h2>
            <p className="text-gray-300">
              THE SERVICE IS PROVIDED &quot;AS IS&quot; AND &quot;AS AVAILABLE.&quot; WE MAKE NO WARRANTIES, EXPRESS OR IMPLIED, 
              INCLUDING IMPLIED WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, AND NON-INFRINGEMENT. 
              WE DO NOT WARRANT THAT THE SERVICE WILL BE UNINTERRUPTED, ERROR-FREE, OR COMPLETELY SECURE.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">7. Limitation of Liability</h2>
            <p className="text-gray-300">
              IN NO EVENT SHALL WE BE LIABLE FOR ANY INDIRECT, INCIDENTAL, SPECIAL, CONSEQUENTIAL, OR PUNITIVE 
              DAMAGES, INCLUDING WITHOUT LIMITATION, LOSS OF PROFITS, DATA, USE, GOODWILL, OR OTHER INTANGIBLE LOSSES, 
              RESULTING FROM (I) YOUR USE OR INABILITY TO USE THE SERVICE; (II) ANY UNAUTHORIZED ACCESS TO OR USE 
              OF OUR SERVERS; (III) ANY INTERRUPTION OR CESSATION OF TRANSMISSION TO OR FROM THE SERVICE.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">8. Financial Advice Disclaimer</h2>
            <p className="text-gray-300">
              Advanced Money Tracker is a <strong className="text-white">financial tracking tool</strong>, not a financial advisor. 
              The information provided through our service is for informational purposes only and should not be construed 
              as financial, investment, or legal advice. Always consult with qualified professionals before making 
              financial decisions.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">9. Data Backup</h2>
            <p className="text-gray-300">
              While we use industry-standard practices to protect your data, you are responsible for maintaining 
              backups of your important financial data. We are not responsible for any loss of data due to technical 
              failures or user error.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">10. Termination</h2>
            <p className="text-gray-300">
              We reserve the right to terminate or suspend your account at any time, with or without notice, for 
              any violation of these terms or for any other reason. Upon termination, your right to use the service 
              will immediately cease.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">11. Governing Law</h2>
            <p className="text-gray-300">
              These Terms shall be governed by and construed in accordance with applicable laws. Any disputes 
              arising from these terms shall be resolved through appropriate legal channels.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">12. Changes to Terms</h2>
            <p className="text-gray-300">
              We reserve the right to modify these terms at any time. Your continued use of the service after 
              any changes indicates your acceptance of the new terms.
            </p>
          </section>

          <section className="glass rounded-2xl p-6">
            <h2 className="text-xl font-semibold mb-4 text-white">13. Contact Information</h2>
            <p className="text-gray-300">
              For questions about these Terms of Service, please contact us at:{' '}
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
