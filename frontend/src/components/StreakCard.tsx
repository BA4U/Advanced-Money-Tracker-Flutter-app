import { useEffect, useRef } from 'react';
import { Flame, Star, Trophy } from 'lucide-react';
import { motion, AnimatePresence } from 'framer-motion';
import confetti from 'canvas-confetti';
import './StreakCard.css';

interface StreakCardProps {
    streak: number;
    userName: string;
}

export function StreakCard({ streak, userName }: StreakCardProps) {
    const getBadge = (days: number) => {
        if (days >= 30) return { name: 'Wealth Master', icon: <Trophy size={16} />, color: '#F59E0B' };
        if (days >= 15) return { name: 'Financial Ninja', icon: <Star size={16} />, color: '#8B5CF6' };
        if (days >= 7) return { name: 'Budget Boss', icon: <Flame size={16} />, color: '#EF4444' };
        if (days >= 3) return { name: 'Saver Starter', icon: <Star size={16} />, color: '#10B981' };
        return null;
    };

    const badge = getBadge(streak);
    const previousStreakRef = useRef(streak);

    // Celebrate milestones
    useEffect(() => {
        const milestones = [3, 7, 15, 30];
        const prevStreak = previousStreakRef.current;

        // Check if we just crossed a milestone
        const justCrossedMilestone = milestones.some(
            milestone => prevStreak < milestone && streak >= milestone
        );

        if (justCrossedMilestone && streak > 0) {
            // Trigger confetti celebration
            const duration = 3000;
            const end = Date.now() + duration;

            const frame = () => {
                confetti({
                    particleCount: 2,
                    angle: 60,
                    spread: 55,
                    origin: { x: 0 },
                    colors: ['#EF4444', '#F59E0B', '#10B981', '#8B5CF6']
                });
                confetti({
                    particleCount: 2,
                    angle: 120,
                    spread: 55,
                    origin: { x: 1 },
                    colors: ['#EF4444', '#F59E0B', '#10B981', '#8B5CF6']
                });

                if (Date.now() < end) {
                    requestAnimationFrame(frame);
                }
            };

            frame();
        }

        previousStreakRef.current = streak;
    }, [streak]);

    const displayUserName = userName && userName !== 'Anuj' && userName !== 'User' ? userName : 'there';

    return (
        <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            className="streak-card glass-panel"
        >
            <div className="streak-header">
                <div className="streak-title">
                    <span className="text-secondary text-xs uppercase tracking-wider font-bold">Resilience Streak</span>
                    <h3>{streak} {streak === 1 ? 'Day' : 'Days'}</h3>
                </div>
                {streak > 0 ? (
                    <motion.div
                        initial={{ scale: 0.5, rotate: -20 }}
                        animate={{ scale: 1, rotate: 0 }}
                        className="streak-icon-wrapper active"
                    >
                        <Flame size={32} className="flame-icon" fill="currentColor" />
                    </motion.div>
                ) : (
                    <div className="streak-icon-wrapper inactive">
                        <Flame size={32} className="flame-icon" />
                    </div>
                )}
            </div>

            <div className="streak-content">
                {streak > 0 ? (
                    <p className="streak-message">
                        Great work, <strong>{displayUserName}</strong>! You've maintained your budget for {streak} days.
                    </p>
                ) : (
                    <p className="streak-message inactive">
                        No active streak. Start your journey to financial freedom today!
                    </p>
                )}

                <AnimatePresence>
                    {badge && (
                        <motion.div
                            initial={{ opacity: 0, x: -20 }}
                            animate={{ opacity: 1, x: 0 }}
                            exit={{ opacity: 0, x: 20 }}
                            className="badge-container"
                            style={{ '--badge-color': badge.color } as React.CSSProperties}
                        >
                            <span className="badge-icon">{badge.icon}</span>
                            <span className="badge-name">{badge.name}</span>
                        </motion.div>
                    )}
                </AnimatePresence>
            </div>

            <div className="streak-footer">
                <div className="progress-bar-container">
                    <div
                        className="progress-bar-fill"
                        style={{ width: `${Math.min((streak / 7) * 100, 100)}%` }}
                    />
                </div>
                <span className="text-xs text-secondary mt-1 block">
                    {streak < 7 ? `${7 - streak} more days for next badge` : 'You are on fire!'}
                </span>
            </div>
        </motion.div>
    );
}
