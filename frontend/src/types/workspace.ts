export type WorkspaceRole = 'owner' | 'editor' | 'viewer' | 'commenter';

export interface WorkspaceMember {
    userId: string;
    email: string;
    displayName?: string;
    role: WorkspaceRole;
    joinedAt: number;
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
    return role === 'owner' || role === 'editor';
}

export function canDelete(role: WorkspaceRole): boolean {
    return role === 'owner' || role === 'editor';
}

export function canInvite(role: WorkspaceRole): boolean {
    return role === 'owner';
}

export function canManageMembers(role: WorkspaceRole): boolean {
    return role === 'owner';
}

export function canUseAICoach(): boolean {
    // All roles can use AI Coach
    return true;
}
