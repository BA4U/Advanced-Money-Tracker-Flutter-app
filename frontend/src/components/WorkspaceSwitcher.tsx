import { useState } from 'react';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Plus, ChevronDown, Check, Building2 } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import './WorkspaceSwitcher.css';

export function WorkspaceSwitcher() {
    const { user } = useAuth();
    const {
        workspaces,
        activeWorkspace,
        switchWorkspace,
        createWorkspace,
        loading
    } = useWorkspace();
    const [isOpen, setIsOpen] = useState(false);
    const [isCreating, setIsCreating] = useState(false);
    const [newName, setNewName] = useState('');

    // Load available voices for AI Coach or other components if needed? 
    // Wait, let's stick to the workspace selector logic.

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

    if (workspaces.length === 0) return null;

    const getWorkspaceRoleLabel = (workspace: { ownerId: string; members: Record<string, { role?: string }> }) => {
        if (!user) return 'Member';
        if (workspace.ownerId === user.uid) return 'Owner';
        const role = workspace.members?.[user.uid]?.role || workspace.members?.[user.email || '']?.role;
        if (!role) return 'Member';
        return role.charAt(0).toUpperCase() + role.slice(1);
    };

    const handleCreate = async () => {
        if (newName.trim()) {
            const ws = await createWorkspace(newName.trim());
            if (ws.id) switchWorkspace(ws.id);
            setNewName('');
            setIsCreating(false);
            setIsOpen(false);
        }
    };

    return (
        <div className={`workspace-switcher ${workspaces.length === 1 ? 'workspace-no-switch' : ''}`}>
            {isOpen && <div className="workspace-backdrop" onClick={() => setIsOpen(false)} />}

            <button className="workspace-toggle" onClick={() => workspaces.length > 1 && setIsOpen(!isOpen)}>
                <div className="workspace-toggle-icon">
                    <Building2 size={16} />
                </div>
                <span className="workspace-toggle-name">{activeWorkspace?.name || 'Loading...'}</span>
                {workspaces.length > 1 && (
                    <ChevronDown size={14} className={`workspace-chevron ${isOpen ? 'open' : ''}`} />
                )}
                {workspaces.length === 1 && <div className="workspace-active-dot" />}
            </button>

            {isOpen && (
                <div className="workspace-menu">
                    <div className="workspace-menu-header">Your Workspaces</div>
                    {workspaces.map(ws => (
                        <button
                            key={ws.id}
                            className={`workspace-menu-item ${ws.id === activeWorkspace?.id ? 'active' : ''}`}
                            onClick={() => {
                                switchWorkspace(ws.id || '');
                                setIsOpen(false);
                            }}
                        >
                            <div className="workspace-icon">
                                <Building2 size={18} />
                            </div>
                            <div className="workspace-info">
                                <span className="workspace-name">{ws.name}</span>
                                <span className="workspace-role">{getWorkspaceRoleLabel(ws)}</span>
                            </div>
                            {ws.id === activeWorkspace?.id && <Check size={14} className="workspace-active-check" />}
                        </button>
                    ))}

                    <div className="workspace-divider" />

                    {isCreating ? (
                        <div className="workspace-create-form">
                            <input
                                type="text"
                                placeholder="Workspace name"
                                value={newName}
                                onChange={(e) => setNewName(e.target.value)}
                                onKeyDown={(e) => e.key === 'Enter' && handleCreate()}
                                autoFocus
                            />
                            <div className="create-form-actions">
                                <button className="create-cancel" onClick={() => setIsCreating(false)}>Cancel</button>
                                <button className="create-confirm" onClick={handleCreate}>Create</button>
                            </div>
                        </div>
                    ) : (
                        <button className="workspace-add-btn" onClick={() => setIsCreating(true)}>
                            <Plus size={14} /> <span>New Workspace</span>
                        </button>
                    )}
                </div>
            )}
        </div>
    );
}
