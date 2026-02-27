import { Metadata } from 'next';

export const metadata: Metadata = {
    title: 'Blog | Advanced Money Tracker',
    description: 'Expert financial advice, tips, and guides to help you save money, manage expenses, and achieve your financial goals in India.',
    keywords: 'finance blog, money management tips, saving advice, expense tracking, Indian budgeting',
    openGraph: {
        title: 'Blog | Advanced Money Tracker',
        description: 'Expert financial advice, tips, and guides to help you save money, manage expenses, and achieve your financial goals in India.',
        type: 'website',
    },
};

export default function BlogLayout({
    children,
}: {
    children: React.ReactNode;
}) {
    return children;
}
