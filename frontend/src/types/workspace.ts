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
    photoURL?: string;
    invitedBy?: string;
    invitedByName?: string;
    inviteId?: string;
    role: WorkspaceRole;
    joinedAt: number;
    status?: 'pending' | 'accepted';
    permissions?: WorkspacePermissions;
}

export interface Workspace {
    id?: string;
    name: string;
    ownerId: string;
    members: Record<string, WorkspaceMember>;
    createdAt: number;
    invitedByName?: string; // For invited workspaces
}

export interface WorkspaceInvite {
    id?: string;
    workspaceId: string;
    workspaceName: string;
    email: string;
    role: WorkspaceRole;
    permissions?: WorkspacePermissions;
    invitedBy: string;
    invitedByName: string;
    status: 'pending' | 'accepted' | 'revoked';
    acceptedBy?: string;
    acceptedAt?: number;
    createdAt: number;
}

export interface ResolvedInvitee {
    uid: string;
    email: string;
    displayName: string;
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
