import { blogPosts } from '@/data/blogPosts';
import Navbar from '@/components/Navbar';
import Footer from '@/components/Footer';
import Link from 'next/link';
import { ArrowLeft } from 'lucide-react';

export default function BlogList() {
    return (
        <div className="min-h-screen flex flex-col bg-background">
            <Navbar />
            <main className="flex-grow max-w-4xl mx-auto px-6 py-32 w-full mt-10">
                <Link href="/" className="inline-flex items-center text-azure hover:text-white mb-8 transition-colors">
                    <ArrowLeft className="w-4 h-4 mr-2" />
                    Back to Home
                </Link>
                <h1 className="text-4xl font-bold mb-12">Blog</h1>
                <div className="grid gap-8">
                    {Object.entries(blogPosts).map(([slug, post]) => (
                        <Link href={`/blog/${slug}/`} key={slug} className="block group">
                            <div className="glass p-8 rounded-2xl border border-white/5 group-hover:border-azure/40 transition-all duration-500 hover:shadow-[0_0_30px_rgba(54,136,251,0.15)] relative overflow-hidden">
                                <div className="absolute top-0 left-0 w-1 h-full bg-azure scale-y-0 group-hover:scale-y-100 transition-transform duration-500 origin-top" />
                                <div className="flex gap-4 items-center text-sm text-gray-400 mb-4">
                                    <span className="bg-azure/10 text-azure px-3 py-1 rounded-full text-[10px] uppercase font-bold tracking-widest">{post.category}</span>
                                    <span>•</span>
                                    <span>{post.date}</span>
                                </div>
                                <h2 className="text-2xl font-bold mb-4 group-hover:text-azure transition-colors duration-300">{post.title}</h2>
                                <p className="text-gray-400 leading-relaxed mb-4">{post.excerpt}</p>
                                <div className="flex items-center text-azure font-semibold text-sm group-hover:translate-x-2 transition-transform duration-300">
                                    Read Article <span className="ml-2">→</span>
                                </div>
                            </div>
                        </Link>
                    ))}
                </div>
            </main>
            <Footer />
        </div>
    );
}
