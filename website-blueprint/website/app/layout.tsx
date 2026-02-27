import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Advanced Money Tracker | Clarity for your Capital",
  description: "The premium, AI-powered financial tracker for those who demand more from their money. Track expenses, set goals, and let AI optimize your finances.",
  keywords: ["money tracker", "finance app", "AI finance", "budget tracker", "expense tracker"],
  openGraph: {
    title: "Advanced Money Tracker | Clarity for your Capital",
    description: "The premium, AI-powered financial tracker for those who demand more from their money.",
    type: "website",
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en">
      <head>
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="preconnect" href="https://fonts.gstatic.com" crossOrigin="anonymous" />
        <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@300;400;500;600;700&display=swap" rel="stylesheet" />
      </head>
      <body className="font-jakarta antialiased">
        {children}
      </body>
    </html>
  );
}
