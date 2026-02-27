export type WorkspaceRole = 'owner' | 'admin' | 'editor' | 'viewer' | 'commenter';

export interface WorkspacePermissions {
    transactions: boolean;
    goals: boolean;
    budgets: boolean;
    loans: boolean;
}

export interface WorkspaceMember {
    userId: string;
    email: string;
    displayName?: string;
    role: WorkspaceRole;
    joinedAt: number;
    permissions?: WorkspacePermissions;
}

export interface Workspace {
    id?: string;
    name: string;
    ownerId: string;
    members: Record<string, WorkspaceMember>;
    createdAt: number;
}

export interface Invitation {
    id?: string;
    workspaceId: string;
    workspaceName: string;
    email: string;
    role: WorkspaceRole;
    invitedBy: string;
    invitedByName: string;
    status: 'pending' | 'accepted' | 'rejected';
    token?: string;
    used?: boolean;
    expiresAt?: number;
    createdAt: number;
}

// Permission helpers
export function canEdit(role: WorkspaceRole): boolean {
    return role === 'owner' || role === 'admin' || role === 'editor';
}

export function canDelete(role: WorkspaceRole): boolean {
    return role === 'owner' || role === 'admin' || role === 'editor';
}

export function canInvite(role: WorkspaceRole): boolean {
    return role === 'owner' || role === 'admin';
}

export function canManageMembers(role: WorkspaceRole): boolean {
    return role === 'owner' || role === 'admin';
}

export function canUseAICoach(): boolean {
    // All roles can use AI Coach
    return true;
}
