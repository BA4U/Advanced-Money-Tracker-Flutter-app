import type { SubscriptionPlan, SubscriptionStatus, UserProfile, UserSubscription } from '../types';

const PREMIUM_PLANS = new Set<SubscriptionPlan>(['pro_monthly', 'pro_yearly']);
const ACTIVE_STATUSES = new Set<SubscriptionStatus>(['active', 'trialing']);

const DEFAULT_FREE_SUBSCRIPTION: UserSubscription = {
    plan: 'free',
    status: 'inactive',
    provider: 'none',
    providerCustomerId: null,
    providerSubscriptionId: null,
    currentPeriodStart: null,
    currentPeriodEnd: null,
    cancelAtPeriodEnd: false,
    updatedAt: 0,
};

export interface PlanEntitlements {
    plan: SubscriptionPlan;
    status: SubscriptionStatus;
    isPremium: boolean;
    canUseAiCoach: boolean;
    maxWorkspaceMembers: number;
    hasAdvancedInsights: boolean;
    hasPrioritySupport: boolean;
}

export function getSubscriptionFromProfile(profile: UserProfile | null | undefined): UserSubscription {
    const source = profile?.subscription;
    if (!source) return { ...DEFAULT_FREE_SUBSCRIPTION };

    return {
        ...DEFAULT_FREE_SUBSCRIPTION,
        ...source,
        plan: source.plan || 'free',
        status: source.status || 'inactive',
    };
}

export function isPremiumActive(profile: UserProfile | null | undefined): boolean {
    const subscription = getSubscriptionFromProfile(profile);
    return PREMIUM_PLANS.has(subscription.plan) && ACTIVE_STATUSES.has(subscription.status);
}

export function getPlanEntitlements(profile: UserProfile | null | undefined): PlanEntitlements {
    const subscription = getSubscriptionFromProfile(profile);
    const premium = PREMIUM_PLANS.has(subscription.plan) && ACTIVE_STATUSES.has(subscription.status);

    return {
        plan: premium ? subscription.plan : 'free',
        status: subscription.status,
        isPremium: premium,
        canUseAiCoach: premium,
        maxWorkspaceMembers: premium ? 5 : 1,
        hasAdvancedInsights: premium,
        hasPrioritySupport: premium,
    };
}

export function getPlanLabel(profile: UserProfile | null | undefined): 'Free' | 'Savvy' | 'Pro Max' {
    if (!profile) return 'Free';
    if (profile.tier === 'pro') return 'Pro Max';
    if (profile.tier === 'premium') return 'Savvy';
    return 'Free';
}
