import { blogPosts } from '@/data/blogPosts';
import Navbar from '@/components/Navbar';
import Footer from '@/components/Footer';
import Link from 'next/link';
import { ArrowLeft, Clock, Calendar, Share2, Bookmark, ChevronRight } from 'lucide-react';
import { notFound } from 'next/navigation';
import { Metadata } from 'next';

export async function generateStaticParams() {
    return Object.keys(blogPosts).map((slug) => ({
        slug,
    }));
}

export async function generateMetadata({ params }: { params: { slug: string } }): Promise<Metadata> {
    const post = blogPosts[params.slug as keyof typeof blogPosts];
    if (!post) return {};
    
    return {
        title: `${post.title} | Advanced Money Tracker Blog`,
        description: post.metaDescription,
        keywords: post.keywords?.split(', '),
        openGraph: {
            title: post.title,
            description: post.metaDescription,
            type: 'article',
            publishedTime: post.date,
            authors: ['Advanced Money Tracker'],
        },
        twitter: {
            card: 'summary_large_image',
            title: post.title,
            description: post.metaDescription,
        },
    };
}

function generateJsonLd(post: typeof blogPosts['save-more-money-ai'], slug: string) {
    return {
        '@context': 'https://schema.org',
        '@type': 'BlogPosting',
        headline: post.title,
        description: post.metaDescription,
        image: 'https://advanced-money-tracker.web.app/og-image.png',
        datePublished: post.date,
        dateModified: post.date,
        author: {
            '@type': 'Organization',
            name: 'Advanced Money Tracker',
        },
        publisher: {
            '@type': 'Organization',
            name: 'Advanced Money Tracker',
            logo: {
                '@type': 'ImageObject',
                url: 'https://advanced-money-tracker.web.app/logo.png',
            },
        },
        mainEntityOfPage: {
            '@type': 'WebPage',
            '@id': `https://advanced-money-tracker-web.web.app/blog/${slug}/`,
        },
        keywords: post.keywords,
        articleSection: post.category,
    };
}

function extractHeadings(content: string): { id: string; text: string; level: number }[] {
    const headingRegex = /<h([2-3]) id="([^"]+)">([^<]+)<\/h[2-3]>/g;
    const headings: { id: string; text: string; level: number }[] = [];
    let match;
    
    while ((match = headingRegex.exec(content)) !== null) {
        headings.push({
            level: parseInt(match[1]),
            id: match[2],
            text: match[3],
        });
    }
    
    return headings;
}

export default function BlogPost({ params }: { params: { slug: string } }) {
    const post = blogPosts[params.slug as keyof typeof blogPosts];

    if (!post) {
        notFound();
    }

    const headings = extractHeadings(post.content);
    const relatedPosts = Object.entries(blogPosts)
        .filter(([slug]) => slug !== params.slug)
        .filter(([, p]) => p.category === post.category)
        .slice(0, 2);

    const jsonLd = generateJsonLd(post, params.slug);

    return (
        <div className="min-h-screen flex flex-col bg-background">
            <script
                type="application/ld+json"
                dangerouslySetInnerHTML={{ __html: JSON.stringify(jsonLd) }}
            />
            <Navbar />
            <main className="flex-grow pt-24 pb-24">
                <div className="max-w-7xl mx-auto px-4 sm:px-6">
                    <Link href="/blog/" className="inline-flex items-center text-azure hover:text-white mb-8 transition-colors font-medium group">
                        <ArrowLeft className="w-4 h-4 mr-2 group-hover:-translate-x-1 transition-transform" />
                        Back to Articles
                    </Link>

                    <div className="grid lg:grid-cols-12 gap-12">
                        <article className="lg:col-span-8">
                            <header className="mb-12">
                                <div className="flex flex-wrap gap-3 items-center mb-6">
                                    <span className="bg-azure/10 text-azure px-4 py-1.5 rounded-full text-xs uppercase font-bold tracking-widest">{post.category}</span>
                                    <div className="flex items-center text-gray-500 text-sm">
                                        <Calendar className="w-4 h-4 mr-1.5" />
                                        {post.date}
                                    </div>
                                    <div className="flex items-center text-gray-500 text-sm">
                                        <Clock className="w-4 h-4 mr-1.5" />
                                        {post.readTime}
                                    </div>
                                </div>

                                <h1 className="text-3xl sm:text-4xl md:text-5xl lg:text-6xl font-bold mb-8 text-white leading-[1.15] tracking-tight">
                                    {post.title}
                                </h1>

                                <div className="h-1 w-16 gold-gradient rounded-full mb-8" />

                                <p className="text-xl md:text-2xl text-gray-400 font-light leading-relaxed border-l-4 border-azure/40 pl-6 py-3 italic">
                                    {post.excerpt}
                                </p>

                                <div className="flex gap-3 mt-8 pt-6 border-t border-white/5">
                                    <button className="flex items-center gap-2 text-gray-400 hover:text-azure transition-colors text-sm">
                                        <Share2 className="w-4 h-4" />
                                        Share
                                    </button>
                                    <button className="flex items-center gap-2 text-gray-400 hover:text-azure transition-colors text-sm">
                                        <Bookmark className="w-4 h-4" />
                                        Save
                                    </button>
                                </div>
                            </header>

                            <div className="blog-content text-gray-300 leading-[1.9] text-lg" dangerouslySetInnerHTML={{ __html: post.content }} />

                            <div className="mt-16 pt-10 border-t border-white/10">
                                <div className="glass rounded-2xl p-8 bg-gradient-to-r from-azure/10 to-transparent border border-azure/20">
                                    <h3 className="text-xl font-bold text-white mb-4">Ready to Start Saving?</h3>
                                    <p className="text-gray-400 mb-6">Join thousands of Indians who use Advanced Money Tracker to manage their finances smartly.</p>
                                    <Link href="/" className="inline-flex items-center gap-2 bg-azure hover:bg-azure/80 text-white px-6 py-3 rounded-xl font-semibold transition-all hover:scale-105">
                                        Get Started Free <ChevronRight className="w-5 h-5" />
                                    </Link>
                                </div>
                            </div>

                            {relatedPosts.length > 0 && (
                                <div className="mt-16">
                                    <h3 className="text-2xl font-bold text-white mb-8">Related Articles</h3>
                                    <div className="grid sm:grid-cols-2 gap-6">
                                        {relatedPosts.map(([slug, related]) => (
                                            <Link href={`/blog/${slug}/`} key={slug} className="group block">
                                                <div className="glass p-6 rounded-xl border border-white/5 group-hover:border-azure/30 transition-all duration-300">
                                                    <span className="text-azure text-xs font-bold tracking-wider uppercase">{related.category}</span>
                                                    <h4 className="text-lg font-bold text-white mt-2 group-hover:text-azure transition-colors">{related.title}</h4>
                                                    <p className="text-gray-500 text-sm mt-2 line-clamp-2">{related.excerpt}</p>
                                                </div>
                                            </Link>
                                        ))}
                                    </div>
                                </div>
                            )}
                        </article>

                        <aside className="lg:col-span-4">
                            <div className="sticky top-28">
                                {headings.length > 0 && (
                                    <div className="glass rounded-2xl p-6 border border-white/5 mb-8">
                                        <h4 className="text-sm font-bold text-white uppercase tracking-wider mb-4 flex items-center gap-2">
                                            <span className="w-1 h-4 bg-azure rounded-full" />
                                            Table of Contents
                                        </h4>
                                        <nav className="space-y-2">
                                            {headings.map((heading) => (
                                                <a
                                                    key={heading.id}
                                                    href={`#${heading.id}`}
                                                    className={`block text-sm transition-colors duration-200 ${
                                                        heading.level === 2
                                                            ? 'text-gray-400 hover:text-azure pl-0'
                                                            : 'text-gray-500 hover:text-gray-300 pl-4'
                                                    }`}
                                                >
                                                    {heading.text}
                                                </a>
                                            ))}
                                        </nav>
                                    </div>
                                )}

                                <div className="glass rounded-2xl p-6 border border-white/5">
                                    <h4 className="text-sm font-bold text-white uppercase tracking-wider mb-4">Popular Categories</h4>
                                    <div className="flex flex-wrap gap-2">
                                        {['Finance Tips', 'How-To', 'Product Updates', 'Budgeting'].map((cat) => (
                                            <Link key={cat} href="/blog/" className="text-xs bg-white/5 hover:bg-azure/20 text-gray-400 hover:text-azure px-3 py-1.5 rounded-full transition-colors">
                                                {cat}
                                            </Link>
                                        ))}
                                    </div>
                                </div>
                            </div>
                        </aside>
                    </div>
                </div>
            </main>
            <Footer />
        </div>
    );
}
