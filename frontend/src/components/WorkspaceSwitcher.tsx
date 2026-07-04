import { useState } from 'react';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { ChevronDown, Check, Building2, User, Users } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { updateDoc, doc } from 'firebase/firestore';
import { db } from '../lib/firebase';
import './WorkspaceSwitcher.css';

export function WorkspaceSwitcher() {
    const { user } = useAuth();
    const {
        workspaces,
        invitedWorkspaces,
        activeWorkspace,
        switchWorkspace,
        loading,
        acceptWorkspaceInvitation
    } = useWorkspace();
    const [isOpen, setIsOpen] = useState(false);

    if (loading) {
        return (
            <div className="workspace-switcher" style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '6px 12px', borderRadius: 12, background: 'var(--color-bg-elevated)' }}>
                <img src="/logo.png" alt="AMT Logo" style={{ width: 20, height: 20, borderRadius: 6, flexShrink: 0 }} />
                <span style={{ fontSize: 13, fontWeight: 600, color: 'var(--color-text-muted)' }}>Loading workspace...</span>
            </div>
        );
    }

    // Ensure personal workspace is always available
    const personalWorkspace = user
        ? { id: user.uid, name: 'Personal Workspace', ownerId: user.uid, members: { [user.uid]: { userId: user.uid, email: user.email || '', displayName: user.displayName || '', role: 'owner' as const, joinedAt: Date.now(), status: 'accepted' } } }
        : null;

    const mergedWorkspaces = (() => {
        const allUserWorkspaces = personalWorkspace 
            ? [personalWorkspace, ...workspaces.filter(w => w.id !== personalWorkspace.id), ...invitedWorkspaces]
            : [...workspaces, ...invitedWorkspaces];
            
        // Filter out duplicates just in case
        const seenIds = new Set<string>();
        return allUserWorkspaces.filter(ws => {
            if (!ws.id || seenIds.has(ws.id)) return false;
            seenIds.add(ws.id);
            return true;
        });
    })();

    if (mergedWorkspaces.length === 0) return null;

    const isPersonalWorkspace = (ws: { ownerId: string; id?: string }) => {
        return ws.id === user?.uid;
    };

    const getWorkspaceDisplayName = (ws: any) => {
        if (isPersonalWorkspace(ws)) return 'Personal Workspace';
        if (ws.name === 'Personal Workspace') {
            const member = ws.members?.[user?.uid || ''] || ws.members?.[user?.email || ''];
            if (member && member.invitedByName) {
                return `${member.invitedByName}'s Workspace`;
            }
        }
        return ws.name;
    };

    const getWorkspaceRoleLabel = (workspace: { ownerId: string; id?: string; members: Record<string, { role?: string; invitedByName?: string }> }) => {
        if (!user) return 'Member';
        if (isPersonalWorkspace(workspace)) return 'Owner';
        if (workspace.ownerId === user.uid) return 'Owner';
        const member = workspace.members?.[user.uid] || workspace.members?.[user.email || ''];
        const role = member?.role;
        if (!role) return 'Viewer';
        return role.charAt(0).toUpperCase() + role.slice(1);
    };

    const getMemberCount = (ws: { members?: Record<string, { status?: string }> }) => {
        if (!ws.members) return 1;
        return Object.values(ws.members).filter(m => m.status !== 'pending').length;
    };

    const getWorkspaceSubtext = (ws: { ownerId: string; id?: string; members: Record<string, { role?: string; invitedByName?: string }> }) => {
        if (isPersonalWorkspace(ws)) return 'Your personal space';
        const role = getWorkspaceRoleLabel(ws);
        // For joined workspaces, show "Role · Invited by Name"
        if (ws.ownerId !== user?.uid) {
            const member = ws.members?.[user?.uid || ''] || ws.members?.[user?.email || ''];
            const invitedBy = member?.invitedByName;
            if (invitedBy) return `${role} · by ${invitedBy}`;
        }
        return role;
    };

    return (
        <div className="workspace-switcher">
            {isOpen && <div className="workspace-backdrop" onClick={() => setIsOpen(false)} />}

            <button className="workspace-toggle" onClick={() => setIsOpen(!isOpen)}>
                <div className="workspace-toggle-icon">
                    {isPersonalWorkspace(activeWorkspace || { ownerId: '', id: '' })
                        ? <User size={16} />
                        : <Building2 size={16} />
                    }
                </div>
                <div className="workspace-toggle-text">
                    <span className="workspace-toggle-label">Workspace</span>
                    <span className="workspace-toggle-name" title={getWorkspaceDisplayName(activeWorkspace || { name: 'Personal Workspace', ownerId: '', id: '' })}>
                        {getWorkspaceDisplayName(activeWorkspace || { name: 'Personal Workspace', ownerId: '', id: '' })}
                    </span>
                </div>
                <ChevronDown size={14} className={`workspace-chevron ${isOpen ? 'open' : ''}`} />
            </button>

            {isOpen && (
                <div className="workspace-menu">
                    <div className="workspace-menu-header">Switch Workspace</div>
                    <div className="workspace-list-scroll">
                        {mergedWorkspaces.map(ws => {
                             const isPendingInvitation = invitedWorkspaces.some(inv => inv.id === ws.id);
                             const memberCount = getMemberCount(ws);
                             const isPersonal = isPersonalWorkspace(ws);
                             const isInvited = isPendingInvitation;
                             
                             return (
                                 <button
                                     key={ws.id}
                                     className={`workspace-menu-item ${ws.id === activeWorkspace?.id ? 'active' : ''} ${isPendingInvitation ? 'pending' : ''}`}
                                     onClick={async () => {
                                         if (isInvited) {
                                             try {
                                                 // Accept the invitation first
                                                 await acceptWorkspaceInvitation(ws.id || '');
                                             } catch (error) {
                                                 console.error('Failed to accept invitation:', error);
                                                 return;
                                             }
                                         }
                                         
                                         // Then switch to the workspace
                                         switchWorkspace(ws.id || '');
                                         setIsOpen(false);
                                     }}
                                 >
                                     <div className="workspace-icon">
                                         {isPersonal ? <User size={18} /> : <Building2 size={18} />}
                                     </div>
                                     <div className="workspace-info" title={ws.name}>
                                         <span className="workspace-name">{getWorkspaceDisplayName(ws)}</span>
                                         <div className="workspace-meta">
                                             <span className="workspace-role">{getWorkspaceSubtext(ws)}</span>
                                             <span className="workspace-members">
                                                 <Users size={12} />
                                                 {memberCount}
                                             </span>
                                         </div>
                                         {isPendingInvitation && (
                                             <span className="workspace-pending-badge">Invitation Pending</span>
                                         )}
                                     </div>
                                     {ws.id === activeWorkspace?.id && <Check size={14} className="workspace-active-check" />}
                                 </button>
                             );
                         })}
                    </div>
                    
                    {/* Invitation Section */}
                    {invitedWorkspaces.length > 0 && (
                        <div className="workspace-invitations-section">
                            <div className="workspace-invitations-header">
                                <Building2 size={14} />
                                <span>Pending Invitations</span>
                            </div>
                            <div className="workspace-invitations-list">
                                {invitedWorkspaces.map(invite => (
                                    <div key={invite.id} className="workspace-invitation-item">
                                        <div className="workspace-invitation-icon">
                                            <Building2 size={16} />
                                        </div>
                                        <div className="workspace-invitation-info">
                                            <span className="workspace-invitation-name">{invite.name}</span>
                                            <span className="workspace-invitation-role">
                                                {getWorkspaceRoleLabel(invite)} · Invited by {invite.invitedByName || 'Owner'}
                                            </span>
                                        </div>
                                        <div className="workspace-invitation-actions">
                                            <button 
                                                className="workspace-invitation-accept"
                                                onClick={async (e) => {
                                                    e.stopPropagation();
                                                    try {
                                                        // Accept the invitation
                                                        await acceptWorkspaceInvitation(invite.id || '');
                                                        // Close the dropdown
                                                        setIsOpen(false);
                                                    } catch (error) {
                                                        console.error('Failed to accept invitation:', error);
                                                    }
                                                }}
                                            >
                                                Join
                                            </button>
                                            <button 
                                                className="workspace-invitation-decline"
                                                onClick={async (e) => {
                                                    e.stopPropagation();
                                                    try {
                                                        // Decline the invitation - mark as declined in Firestore
                                                        await updateDoc(doc(db, 'workspace_invites', invite.id || ''), {
                                                            status: 'declined',
                                                            declinedAt: Date.now()
                                                        });
                                                        // Refresh the workspace list to remove this invitation
                                                        setIsOpen(false);
                                                    } catch (error) {
                                                        console.error('Failed to decline invitation:', error);
                                                    }
                                                }}
                                            >
                                                Decline
                                            </button>
                                        </div>
                                    </div>
                                ))}
                            </div>
                        </div>
                    )}
                    
                    {/* Help Section */}
                    <div className="workspace-help-section">
                        <div className="workspace-help-title">How to join a workspace?</div>
                        <div className="workspace-help-text">
                            1. Ask the workspace owner to invite you by email<br/>
                            2. Accept the invitation from your notifications (bell icon) or click "Join" above<br/>
                            3. You'll receive an email confirmation when you join
                        </div>
                    </div>
                </div>
            )}
        </div>
    );
}
