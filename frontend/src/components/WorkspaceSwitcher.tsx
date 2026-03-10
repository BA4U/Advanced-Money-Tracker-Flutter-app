import { useState } from 'react';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { ChevronDown, Check, Building2, User } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import './WorkspaceSwitcher.css';

export function WorkspaceSwitcher() {
    const { user } = useAuth();
    const {
        workspaces,
        invitedWorkspaces,
        activeWorkspace,
        switchWorkspace,
        loading
    } = useWorkspace();
    const [isOpen, setIsOpen] = useState(false);

    if (loading) {
        return (
            <div className="workspace-switcher workspace-toggle--skeleton">
                <div className="workspace-toggle">
                    <div className="workspace-skeleton-icon" />
                    <div className="workspace-skeleton-text" />
                    <ChevronDown size={14} className="workspace-chevron" />
                </div>
            </div>
        );
    }

    // Ensure personal workspace is always available
    const personalWorkspace = user
        ? { id: user.uid, name: 'Personal Workspace', ownerId: user.uid, members: {} as any }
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
        if (!role) return 'Member';
        return role.charAt(0).toUpperCase() + role.slice(1);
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
                <span className="workspace-toggle-name" title={getWorkspaceDisplayName(activeWorkspace || { name: 'Personal Workspace', ownerId: '', id: '' })}>
                    {getWorkspaceDisplayName(activeWorkspace || { name: 'Personal Workspace', ownerId: '', id: '' })}
                </span>
                <ChevronDown size={14} className={`workspace-chevron ${isOpen ? 'open' : ''}`} />
            </button>

            {isOpen && (
                <div className="workspace-menu">
                    <div className="workspace-menu-header">Your Workspaces</div>
                    <div className="workspace-list-scroll">
                        {mergedWorkspaces.map(ws => (
                            <button
                                key={ws.id}
                                className={`workspace-menu-item ${ws.id === activeWorkspace?.id ? 'active' : ''}`}
                                onClick={() => {
                                    switchWorkspace(ws.id || '');
                                    setIsOpen(false);
                                }}
                            >
                                <div className="workspace-icon">
                                    {isPersonalWorkspace(ws) ? <User size={18} /> : <Building2 size={18} />}
                                </div>
                                <div className="workspace-info" title={ws.name}>
                                    <span className="workspace-name">{getWorkspaceDisplayName(ws)}</span>
                                    <span className="workspace-role">{getWorkspaceSubtext(ws)}</span>
                                </div>
                                {ws.id === activeWorkspace?.id && <Check size={14} className="workspace-active-check" />}
                            </button>
                        ))}
                    </div>
                </div>
            )}
        </div>
    );
}
