import { createContext, useContext, useState, useEffect, type ReactNode } from 'react';
import { arrayUnion, collection, doc, getDoc, getDocs, query, setDoc, updateDoc, where } from 'firebase/firestore';
import { db } from '../lib/firebase';
import { useAuth } from '../hooks/useAuth';
import { createNotification } from '../services/notificationService';
import type { ResolvedInvitee, Workspace, WorkspaceMember, WorkspacePermissions, WorkspaceRole } from '../types/workspace';

interface WorkspaceContextType {
    workspaces: Workspace[];
    activeWorkspace: Workspace | null;
    activeWorkspaceId: string | null;
    loading: boolean;
    switchWorkspace: (workspaceId: string) => void;
    createWorkspace: (name: string) => Promise<Workspace>;
    updateWorkspace: (workspaceId: string, updates: Partial<Workspace>) => Promise<void>;
    addMember: (workspaceId: string, memberName: string, role: WorkspaceRole, permissions?: WorkspacePermissions) => Promise<ResolvedInvitee>;
    removeMember: (workspaceId: string, userId: string) => Promise<void>;
    acceptWorkspaceInvitation: (workspaceId: string) => Promise<void>;
    isOwner: boolean;
    isEditor: boolean;
    currentUserRole: WorkspaceRole | null;
    invitedWorkspaces: Workspace[];
    pendingInvitedWorkspaces: Workspace[];
}

const WorkspaceContext = createContext<WorkspaceContextType | null>(null);

export function WorkspaceProvider({ children }: { children: ReactNode }) {
    const { user } = useAuth();
    const [workspaces, setWorkspaces] = useState<Workspace[]>([]);
    const [invitedWorkspaces, setInvitedWorkspaces] = useState<Workspace[]>([]);
    const [pendingInvitedWorkspaces, setPendingInvitedWorkspaces] = useState<Workspace[]>([]);
    const [activeWorkspaceId, setActiveWorkspaceId] = useState<string | null>(null);
    const [loading, setLoading] = useState(true);

    const activeWorkspace = [...workspaces, ...invitedWorkspaces].find(w => w.id === activeWorkspaceId) || null;

    const getWorkspaceMemberRole = (workspace: Workspace | null | undefined): WorkspaceRole | null => {
        if (!workspace || !user) return null;
        const email = user.email || '';
        return workspace.members?.[user.uid]?.role
            || (email ? workspace.members?.[email]?.role : undefined)
            || null;
    };

    const canManageWorkspace = (workspace: Workspace | null | undefined): boolean => {
        if (!workspace || !user) return false;
        if (workspace.ownerId === user.uid) return true;
        // Legacy fallback: some old documents may represent ownership via membership role.
        return getWorkspaceMemberRole(workspace) === 'owner';
    };

    const isOwner = canManageWorkspace(activeWorkspace);
    const userRole = getWorkspaceMemberRole(activeWorkspace);
    const isEditor = isOwner || userRole === 'admin' || userRole === 'editor';
    const currentUserRole = isOwner ? 'owner' : (userRole || null);

    useEffect(() => {
        if (!user) {
            setWorkspaces([]);
            setInvitedWorkspaces([]);
            setPendingInvitedWorkspaces([]);
            setActiveWorkspaceId(null);
            setLoading(false);
            return;
        }

        const loadWorkspaces = async () => {
            try {
                const userDoc = await getDoc(doc(db, 'users', user.uid));
                const userData = userDoc.data();
                const acceptedInviteIds = new Set<string>(
                    Array.isArray(userData?.acceptedWorkspaceInvites) ? userData.acceptedWorkspaceInvites : []
                );

                const ownedWs: Workspace[] = [];
                const invitedWs: Workspace[] = [];
                const pendingWs: Workspace[] = [];

                if (userData?.workspaces && userData.workspaces.length > 0) {
                    for (const wsId of userData.workspaces) {
                        const wsDoc = await getDoc(doc(db, 'workspaces', wsId));
                        if (wsDoc.exists()) {
                            ownedWs.push({ id: wsDoc.id, ...wsDoc.data() } as Workspace);
                        }
                    }
                }

                const userEmail = (user.email || '').trim();
                const invitedByMembership = new Map<string, Workspace>();

                const loadInvitesForMemberKey = async (memberKey: string) => {
                    if (!memberKey) return;
                    const invitesQuery = query(
                        collection(db, 'workspaces'),
                        where(`members.${memberKey}`, '!=', null)
                    );
                    const invitesSnap = await getDocs(invitesQuery);
                    invitesSnap.forEach(wsDoc => {
                        invitedByMembership.set(wsDoc.id, { id: wsDoc.id, ...wsDoc.data() } as Workspace);
                    });
                };

                await Promise.all([
                    loadInvitesForMemberKey(user.uid),
                    userEmail ? loadInvitesForMemberKey(userEmail) : Promise.resolve(),
                ]);

                invitedByMembership.forEach((workspace) => {
                    if (ownedWs.some(w => w.id === workspace.id)) return;
                    const member = workspace.members?.[user.uid] || (userEmail ? workspace.members?.[userEmail] : undefined);
                    if (!member) return;

                    const hasAcceptedFlag = Boolean(workspace.id && acceptedInviteIds.has(workspace.id));
                    const isAccepted = member.status === 'accepted' || !member.status || hasAcceptedFlag;

                    if (isAccepted) {
                        invitedWs.push(workspace);
                    } else {
                        pendingWs.push(workspace);
                    }
                });

                setWorkspaces(ownedWs);
                setInvitedWorkspaces(invitedWs);
                setPendingInvitedWorkspaces(pendingWs);

                const lastActive = userData?.lastActiveWorkspace;
                const allWorkspaces = [...ownedWs, ...invitedWs];
                const validLastActive = lastActive || null;
                if (validLastActive && allWorkspaces.find(w => w.id === validLastActive)) {
                    setActiveWorkspaceId(validLastActive);
                } else if (ownedWs.length > 0 && ownedWs[0].id) {
                    setActiveWorkspaceId(ownedWs[0].id);
                } else if (invitedWs.length > 0 && invitedWs[0].id) {
                    setActiveWorkspaceId(invitedWs[0].id);
                } else {
                    const defaultWorkspace: Workspace = {
                        id: user.uid,
                        name: 'My Workspace',
                        ownerId: user.uid,
                        members: {},
                        createdAt: Date.now()
                    };
                    await setDoc(doc(db, 'workspaces', user.uid), defaultWorkspace);
                    await updateDoc(doc(db, 'users', user.uid), {
                        workspaces: [user.uid],
                        lastActiveWorkspace: user.uid
                    });
                    ownedWs.push(defaultWorkspace);
                    setWorkspaces([...ownedWs]);
                    setActiveWorkspaceId(user.uid);
                }
            } catch (err) {
                console.error('Error loading workspaces:', err);
                const defaultWorkspace: Workspace = {
                    id: user.uid,
                    name: 'My Workspace',
                    ownerId: user.uid,
                    members: {},
                    createdAt: Date.now()
                };
                setWorkspaces([defaultWorkspace]);
                setInvitedWorkspaces([]);
                setPendingInvitedWorkspaces([]);
                setActiveWorkspaceId(user.uid);
            } finally {
                setLoading(false);
            }
        };

        loadWorkspaces();
    }, [user]);

    const switchWorkspace = (workspaceId: string) => {
        const accessibleWorkspaceIds = new Set(
            [...workspaces, ...invitedWorkspaces]
                .map(w => w.id)
                .filter((id): id is string => Boolean(id))
        );

        if (!accessibleWorkspaceIds.has(workspaceId)) return;

        setActiveWorkspaceId(workspaceId);
        if (user) {
            updateDoc(doc(db, 'users', user.uid), {
                lastActiveWorkspace: workspaceId
            }).catch(() => { });
        }
    };

    const createWorkspace = async (name: string): Promise<Workspace> => {
        if (!user) throw new Error('Must be logged in');

        const workspaceId = `${user.uid}_${Date.now()}`;
        const newWorkspace: Workspace = {
            id: workspaceId,
            name,
            ownerId: user.uid,
            members: {},
            createdAt: Date.now()
        };

        await setDoc(doc(db, 'workspaces', workspaceId), newWorkspace);
        const currentOwnedWs = workspaces.map(w => w.id).filter(Boolean);
        await updateDoc(doc(db, 'users', user.uid), {
            workspaces: [...currentOwnedWs, workspaceId]
        }).catch(() => { });

        setWorkspaces([...workspaces, newWorkspace]);
        return newWorkspace;
    };

    const updateWorkspace = async (workspaceId: string, updates: Partial<Workspace>) => {
        if (!user) throw new Error('Must be logged in');
        const allWorkspaces = [...workspaces, ...invitedWorkspaces, ...pendingInvitedWorkspaces];
        const currentWorkspace = allWorkspaces.find(w => w.id === workspaceId);
        const canCurrentUserManage = canManageWorkspace(currentWorkspace);

        if (currentWorkspace && !canCurrentUserManage) {
            throw new Error('Only the workspace owner can update workspace settings.');
        }

        if (currentWorkspace && currentWorkspace.ownerId && updates.ownerId && updates.ownerId !== currentWorkspace.ownerId) {
            throw new Error('Owner access is immutable unless ownership transfer is explicitly implemented.');
        }

        if (!currentWorkspace?.ownerId && updates.ownerId && updates.ownerId !== user.uid) {
            throw new Error('Owner access is immutable unless ownership transfer is explicitly implemented.');
        }

        const updatesWithOwnerId: Partial<Workspace> = {
            ...updates,
            ownerId: currentWorkspace?.ownerId || updates.ownerId || user.uid
        };

        await setDoc(doc(db, 'workspaces', workspaceId), updatesWithOwnerId, { merge: true });
        setWorkspaces(workspaces.map(w =>
            w.id === workspaceId ? { ...w, ...updatesWithOwnerId } : w
        ));
        setInvitedWorkspaces(invitedWorkspaces.map(w =>
            w.id === workspaceId ? { ...w, ...updatesWithOwnerId } : w
        ));
        setPendingInvitedWorkspaces(pendingInvitedWorkspaces.map(w =>
            w.id === workspaceId ? { ...w, ...updatesWithOwnerId } : w
        ));
    };

    const resolveInviteeByName = async (memberName: string): Promise<ResolvedInvitee> => {
        const trimmedName = memberName.trim();
        if (!trimmedName) throw new Error('Member name is required.');

        const normalizedName = trimmedName.toLowerCase();
        const exactNameQuery = query(collection(db, 'users'), where('displayName', '==', trimmedName));
        const exactNameSnapshot = await getDocs(exactNameQuery);

        let matches = exactNameSnapshot.docs.map(docSnap => {
            const data = docSnap.data() as { email?: string | null; displayName?: string | null };
            return {
                uid: docSnap.id,
                email: (data.email || '').trim(),
                displayName: (data.displayName || '').trim() || (data.email || '').split('@')[0] || 'User',
            };
        }).filter(candidate => Boolean(candidate.email));

        if (matches.length === 0) {
            const allUsersSnapshot = await getDocs(collection(db, 'users'));
            matches = allUsersSnapshot.docs.map(docSnap => {
                const data = docSnap.data() as { email?: string | null; displayName?: string | null };
                return {
                    uid: docSnap.id,
                    email: (data.email || '').trim(),
                    displayName: (data.displayName || '').trim() || (data.email || '').split('@')[0] || 'User',
                };
            }).filter(candidate => {
                const candidateName = candidate.displayName.toLowerCase();
                const candidateEmail = candidate.email.toLowerCase();
                return candidateName === normalizedName || candidateEmail === normalizedName;
            });
        }

        const uniqueMatches = matches.filter((candidate, index, arr) =>
            arr.findIndex(item => item.uid === candidate.uid) === index
        );

        if (uniqueMatches.length === 0) {
            throw new Error('No user found with that name. Ask them to set their display name first.');
        }

        if (uniqueMatches.length > 1) {
            throw new Error('Multiple users match that name. Use the exact display name to invite.');
        }

        return uniqueMatches[0];
    };

    const addMember = async (workspaceId: string, memberName: string, role: WorkspaceRole, permissions?: WorkspacePermissions): Promise<ResolvedInvitee> => {
        if (!user) throw new Error('Must be logged in');
        if (role === 'owner') throw new Error('Owner role cannot be assigned through invitations.');

        const allWorkspaces = [...workspaces, ...invitedWorkspaces, ...pendingInvitedWorkspaces];
        const workspace = allWorkspaces.find(w => w.id === workspaceId);
        if (!workspace) throw new Error('Workspace not found.');
        if (!canManageWorkspace(workspace)) throw new Error('Only the workspace owner can invite members.');

        const invitee = await resolveInviteeByName(memberName);
        if (invitee.uid === user.uid) throw new Error('You cannot invite yourself.');

        const member: WorkspaceMember = {
            userId: invitee.uid,
            email: invitee.email,
            displayName: invitee.displayName,
            invitedBy: user.uid,
            invitedByName: user.displayName || user.email?.split('@')[0] || 'Workspace owner',
            role,
            joinedAt: Date.now(),
            status: 'pending',
            ...(permissions && { permissions })
        };

        const updatedMembers = { ...workspace.members, [invitee.uid]: member };
        await updateWorkspace(workspaceId, { members: updatedMembers });

        const inviterName = user.displayName?.trim() || user.email?.split('@')[0] || 'Workspace owner';
        try {
            await createNotification(
                invitee.uid,
                'invite',
                `${inviterName} invited you to ${workspace.name}`,
                `Role: ${role}. Open this notification to accept and switch workspaces.`,
                `/settings?inviteWorkspace=${workspaceId}`
            );
        } catch (notificationError) {
            // Invitation should still succeed even if notification permissions/config are restricted.
            console.warn('Invitation created but notification could not be delivered:', notificationError);
        }

        return invitee;
    };

    const removeMember = async (workspaceId: string, userId: string) => {
        if (!user) throw new Error('Must be logged in');

        const allWorkspaces = [...workspaces, ...invitedWorkspaces, ...pendingInvitedWorkspaces];
        const workspace = allWorkspaces.find(w => w.id === workspaceId);
        if (!workspace) throw new Error('Workspace not found.');
        if (!canManageWorkspace(workspace)) throw new Error('Only the workspace owner can remove members.');
        const ownerEmailKey = user.email || '';
        if (userId === workspace.ownerId || (!workspace.ownerId && (userId === user.uid || (ownerEmailKey && userId === ownerEmailKey)))) {
            throw new Error('Owner access is immutable until explicit ownership transfer.');
        }

        const { [userId]: _, ...remainingMembers } = workspace.members;
        await updateWorkspace(workspaceId, { members: remainingMembers });
    };

    const acceptWorkspaceInvitation = async (workspaceId: string) => {
        if (!user) throw new Error('Must be logged in');
        const invitedWorkspace = pendingInvitedWorkspaces.find(ws => ws.id === workspaceId)
            || invitedWorkspaces.find(ws => ws.id === workspaceId);
        if (!invitedWorkspace) throw new Error('Invitation not found.');

        if (invitedWorkspaces.some(ws => ws.id === workspaceId)) {
            setActiveWorkspaceId(workspaceId);
            return;
        }

        await setDoc(doc(db, 'users', user.uid), {
            acceptedWorkspaceInvites: arrayUnion(workspaceId),
            lastActiveWorkspace: workspaceId
        }, { merge: true });

        setPendingInvitedWorkspaces(prev => prev.filter(ws => ws.id !== workspaceId));
        setInvitedWorkspaces(prev => {
            if (prev.some(ws => ws.id === workspaceId)) return prev;
            return [...prev, invitedWorkspace];
        });
        setActiveWorkspaceId(workspaceId);
    };

    return (
        <WorkspaceContext.Provider value={{
            workspaces: [...workspaces, ...invitedWorkspaces],
            activeWorkspace,
            activeWorkspaceId,
            loading,
            switchWorkspace,
            createWorkspace,
            updateWorkspace,
            addMember,
            removeMember,
            acceptWorkspaceInvitation,
            isOwner,
            isEditor,
            currentUserRole,
            invitedWorkspaces,
            pendingInvitedWorkspaces
        }}>
            {children}
        </WorkspaceContext.Provider>
    );
}

export function useWorkspace() {
    const context = useContext(WorkspaceContext);
    if (!context) {
        throw new Error('useWorkspace must be used within a WorkspaceProvider');
    }
    return context;
}
