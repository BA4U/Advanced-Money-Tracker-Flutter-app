/**
 * Feature Gates
 * 
 * Server-side checks for premium feature access.
 * Used by callable functions and security rules logic.
 */

const admin = require('firebase-admin');

const COLLECTIONS = {
  USERS: 'users',
  USER_USAGE: 'user_usage',
};

// Feature definitions with their access requirements
const FEATURE_CONFIG = {
  expense: {
    description: 'Add expenses',
    checkType: 'usage_limit',
    counterField: 'expenseCount',
    freeLimit: 50,
    premiumLimit: null, // unlimited
  },
  goal: {
    description: 'Create goals',
    checkType: 'usage_limit',
    counterField: 'goalCount',
    freeLimit: 2,
    premiumLimit: null,
  },
  ai_coach: {
    description: 'AI coach messages',
    checkType: 'usage_limit',
    counterField: 'aiCoachMessagesToday',
    freeLimit: 3,
    premiumLimit: null,
  },
  export: {
    description: 'Export data (CSV/PDF)',
    checkType: 'premium_only',
  },
  multi_currency: {
    description: 'Multi-currency support',
    checkType: 'premium_only',
  },
  analytics: {
    description: 'Advanced analytics',
    checkType: 'premium_only',
  },
};

/**
 * Check if user can access a specific feature
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {string} feature - Feature name
 * @param {object} db - Firestore database instance
 * @returns {object} - { allowed: boolean, reason: string, currentUsage: number, limit: number }
 */
async function checkAccess(uid, feature, db) {
  const config = FEATURE_CONFIG[feature];
  if (!config) {
    return {
      allowed: false,
      reason: `Unknown feature: ${feature}`,
      currentUsage: 0,
      limit: 0,
    };
  }

  // Get user data
  const userDoc = await db.collection(COLLECTIONS.USERS).doc(uid).get();
  if (!userDoc.exists) {
    return {
      allowed: false,
      reason: 'User not found',
      currentUsage: 0,
      limit: 0,
    };
  }

  const userData = userDoc.data();
  const isPremium = userData.isPremium || false;

  // Handle premium-only features
  if (config.checkType === 'premium_only') {
    if (isPremium) {
      return {
        allowed: true,
        reason: 'Premium access granted',
        currentUsage: 0,
        limit: null,
      };
    }

    return {
      allowed: false,
      reason: 'Premium feature. Upgrade to access.',
      currentUsage: 0,
      limit: 0,
      upgradeRequired: true,
    };
  }

  // Handle usage-limited features
  if (config.checkType === 'usage_limit') {
    // Premium users have unlimited access
    if (isPremium) {
      return {
        allowed: true,
        reason: 'Unlimited access (premium)',
        currentUsage: 0,
        limit: null,
      };
    }

    // Get usage data
    const usageDoc = await db.collection(COLLECTIONS.USER_USAGE).doc(uid).get();
    const usageData = usageDoc.exists ? usageDoc.data() : {};
    const currentUsage = usageData[config.counterField] || 0;
    const limit = config.freeLimit;

    if (currentUsage >= limit) {
      return {
        allowed: false,
        reason: `Usage limit reached (${currentUsage}/${limit}). Upgrade for unlimited access.`,
        currentUsage,
        limit,
        upgradeRequired: true,
      };
    }

    return {
      allowed: true,
      reason: 'Within usage limit',
      currentUsage,
      limit,
      remaining: limit - currentUsage,
    };
  }

  return {
    allowed: false,
    reason: 'Unknown check type',
    currentUsage: 0,
    limit: 0,
  };
}

/**
 * Get all feature access status for a user
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} db - Firestore database instance
 * @returns {object} - Map of feature names to access status
 */
async function getAllFeatureAccess(uid, db) {
  const results = {};

  for (const feature of Object.keys(FEATURE_CONFIG)) {
    results[feature] = await checkAccess(uid, feature, db);
  }

  return results;
}

/**
 * Get feature configuration
 * 
 * @param {string} feature - Feature name
 * @returns {object} - Feature configuration
 */
function getFeatureConfig(feature) {
  return FEATURE_CONFIG[feature] || null;
}

/**
 * Get all feature configurations
 * 
 * @returns {object} - All feature configurations
 */
function getAllFeatureConfigs() {
  return FEATURE_CONFIG;
}

module.exports = {
  checkAccess,
  getAllFeatureAccess,
  getFeatureConfig,
  getAllFeatureConfigs,
  FEATURE_CONFIG,
};
