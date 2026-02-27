import { useState } from 'react';
import { X, Eye, Edit3, Shield, Loader2 } from 'lucide-react';
import { Button } from './Button';
import { Input } from './Input';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { useAuth } from '../hooks/useAuth';
import { useToast } from '../contexts/ToastContext';
import clsx from 'clsx';
import type { WorkspaceRole, WorkspacePermissions } from '../types/workspace';
import './InviteTeamModal.css';

interface InviteTeamModalProps {
    onClose: () => void;
}

export function InviteTeamModal({ onClose }: InviteTeamModalProps) {
    const { activeWorkspace, addMember } = useWorkspace();
    const { user } = useAuth();
    const { showToast } = useToast();

    const [memberName, setMemberName] = useState('');
    const [role, setRole] = useState<WorkspaceRole>('editor');
    const [permissions, setPermissions] = useState<WorkspacePermissions>({
        transactions: true,
        goals: true,
        budgets: true,
        loans: true
    });
    const [loading, setLoading] = useState(false);

    const handleInvite = async (e: React.FormEvent) => {
        e.preventDefault();

        if (!memberName.trim() || !activeWorkspace) return;

        setLoading(true);
        try {
            const invitee = await addMember(activeWorkspace.id!, memberName.trim(), role, permissions);

            // Try to send an email invitation using EmailJS
            if (import.meta.env.VITE_EMAILJS_SERVICE_ID && import.meta.env.VITE_EMAILJS_TEMPLATE_ID) {
                try {
                    const emailjs = await import('@emailjs/browser');
                    const inviteTitle = `${invitee.displayName}, you are invited to join ${activeWorkspace.name}`;
                    await emailjs.default.send(
                        import.meta.env.VITE_EMAILJS_SERVICE_ID,
                        import.meta.env.VITE_EMAILJS_TEMPLATE_ID,
                        {
                            to_email: invitee.email,
                            to_name: invitee.displayName,
                            invitee_name: invitee.displayName,
                            subject: inviteTitle,
                            email_subject: inviteTitle,
                            invite_title: inviteTitle,
                            workspace_name: activeWorkspace.name,
                            role: role,
                            inviter_name: user?.displayName || user?.email || 'A team member',
                            invite_link: window.location.origin
                        },
                        import.meta.env.VITE_EMAILJS_PUBLIC_KEY
                    );
                } catch (emailError) {
                    console.error('Failed to send email:', emailError);
                    showToast('Member added but failed to send email notification.', 'warning');
                }
            }

            showToast(`Invitation sent to ${memberName}`, 'success');
            onClose();
        } catch (error: unknown) {
            console.error('Error sending invite:', error);
            const errorObj = error as { code?: string; message?: string };
            const errorMessage = errorObj.code === 'permission-denied'
                ? 'Permission denied. You might not have access to manage this workspace.'
                : errorObj.message || 'Failed to send invite. Please try again.';
            showToast(errorMessage, 'error');
        } finally {
            setLoading(false);
        }
    };

    const togglePermission = (key: keyof WorkspacePermissions) => {
        if (role === 'admin') return; // Admins always have all permissions mapped or it doesn't matter
        setPermissions(prev => ({ ...prev, [key]: !prev[key] }));
    };

    return (
        <div className="modal-overlay" onClick={onClose}>
            <div className="modal-card invite-modal" onClick={(e) => e.stopPropagation()}>
                <div className="modal-header">
                    <h2>Invite Team Member</h2>
                    <button className="modal-close" onClick={onClose} aria-label="Close Modal">
                        <X size={24} />
                    </button>
                </div>

                <form onSubmit={handleInvite} className="invite-form-container">
                    <div className="input-wrapper">
                        <label className="input-label flex items-center gap-2">
                            <span className="text-blue-400">#</span> MEMBER NAME
                        </label>
                        <Input
                            type="text"
                            placeholder="Exact display name (e.g., Amit Sharma)"
                            value={memberName}
                            onChange={(e) => setMemberName(e.target.value)}
                            className="bg-gray-800/50"
                            required
                        />
                    </div>

                    <div className="input-wrapper">
                        <label className="input-label">ROLE</label>
                        <div className="role-selector">
                            <button
                                type="button"
                                className={clsx('role-option', role === 'viewer' && 'active')}
                                onClick={() => setRole('viewer')}
                            >
                                <Eye size={20} className="mb-2" />
                                <span className="role-title">Viewer</span>
                                <span className="role-desc">View only</span>
                            </button>
                            <button
                                type="button"
                                className={clsx('role-option', role === 'editor' && 'active')}
                                onClick={() => setRole('editor')}
                            >
                                <Edit3 size={20} className="mb-2" />
                                <span className="role-title">Editor</span>
                                <span className="role-desc">View + Edit</span>
                            </button>
                            <button
                                type="button"
                                className={clsx('role-option', role === 'admin' && 'active admin')}
                                onClick={() => {
                                    setRole('admin');
                                    setPermissions({ transactions: true, goals: true, budgets: true, loans: true });
                                }}
                            >
                                <Shield size={20} className="mb-2" />
                                <span className="role-title">Admin</span>
                                <span className="role-desc text-blue-400">Full access</span>
                            </button>
                        </div>
                    </div>

                    <div className="input-wrapper mb-2">
                        <label className="input-label">SHARE DATA WITH THIS MEMBER</label>
                        <div className="permissions-list">
                            <PermissionToggle
                                label="Transactions"
                                icon="💲"
                                active={permissions.transactions}
                                onToggle={() => togglePermission('transactions')}
                                disabled={role === 'admin'}
                            />
                            <PermissionToggle
                                label="Goals"
                                icon="🎯"
                                active={permissions.goals}
                                onToggle={() => togglePermission('goals')}
                                disabled={role === 'admin'}
                            />
                            <PermissionToggle
                                label="Budgets"
                                icon="👛"
                                active={permissions.budgets}
                                onToggle={() => togglePermission('budgets')}
                                disabled={role === 'admin'}
                            />
                            <PermissionToggle
                                label="Loans"
                                icon="🏦"
                                active={permissions.loans}
                                onToggle={() => togglePermission('loans')}
                                disabled={role === 'admin'}
                            />
                        </div>
                    </div>

                    <div className="modal-actions gap-4">
                        <Button type="button" variant="ghost" onClick={onClose} className="px-8 border border-white/10 text-white rounded-lg">
                            Cancel
                        </Button>
                        <Button type="submit" variant="primary" disabled={loading || !memberName.trim()} className="px-8 rounded-lg">
                            {loading ? <Loader2 className="animate-spin" size={20} /> : 'Send Invite'}
                        </Button>
                    </div>
                </form>
            </div>
        </div>
    );
}

function PermissionToggle({ label, icon, active, onToggle, disabled }: { label: string, icon: string, active: boolean, onToggle: () => void, disabled?: boolean }) {
    return (
        <div className={clsx("permission-row", disabled && "opacity-70 pointer-events-none")}>
            <div className="flex items-center gap-3">
                <div className="permission-icon-wrapper">
                    <span className="opacity-80">{icon}</span>
                </div>
                <span className="font-medium">{label}</span>
            </div>
            <label className="toggle-switch-custom">
                <input
                    type="checkbox"
                    checked={active}
                    onChange={onToggle}
                    disabled={disabled}
                />
                <span className="slider"></span>
            </label>
        </div>
    );
}
