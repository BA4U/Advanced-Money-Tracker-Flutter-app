import { createContext, useContext, useState, useEffect, type ReactNode } from 'react';
import { doc, getDoc, setDoc, updateDoc, collection, query, where, getDocs } from 'firebase/firestore';
import { db } from '../lib/firebase';
import { useAuth } from '../hooks/useAuth';
import type { Workspace, WorkspaceMember, WorkspaceRole } from '../types/workspace';

interface WorkspaceContextType {
    workspaces: Workspace[];
    activeWorkspace: Workspace | null;
    activeWorkspaceId: string | null;
    loading: boolean;
    switchWorkspace: (workspaceId: string) => void;
    createWorkspace: (name: string) => Promise<Workspace>;
    updateWorkspace: (workspaceId: string, updates: Partial<Workspace>) => Promise<void>;
    addMember: (workspaceId: string, email: string, role: WorkspaceRole, permissions?: any) => Promise<void>;
    removeMember: (workspaceId: string, userId: string) => Promise<void>;
    isOwner: boolean;
    isEditor: boolean;
    currentUserRole: WorkspaceRole | null;
    invitedWorkspaces: Workspace[];
}

const WorkspaceContext = createContext<WorkspaceContextType | null>(null);

export function WorkspaceProvider({ children }: { children: ReactNode }) {
    const { user } = useAuth();
    const [workspaces, setWorkspaces] = useState<Workspace[]>([]);
    const [invitedWorkspaces, setInvitedWorkspaces] = useState<Workspace[]>([]);
    const [activeWorkspaceId, setActiveWorkspaceId] = useState<string | null>(null);
    const [loading, setLoading] = useState(true);

    const activeWorkspace = [...workspaces, ...invitedWorkspaces].find(w => w.id === activeWorkspaceId) || null;

    const isOwner = activeWorkspace?.ownerId === user?.uid;
    const userRole = activeWorkspace?.members?.[user?.uid || '']?.role || activeWorkspace?.members?.[user?.email || '']?.role;
    const isEditor = isOwner || userRole === 'admin' || userRole === 'editor';
    const currentUserRole = isOwner ? 'owner' : (userRole || null);

    useEffect(() => {
        if (!user) {
            setWorkspaces([]);
            setInvitedWorkspaces([]);
            setActiveWorkspaceId(null);
            setLoading(false);
            return;
        }

        const loadWorkspaces = async () => {
            try {
                const userDoc = await getDoc(doc(db, 'users', user.uid));
                const userData = userDoc.data();

                const ownedWs: Workspace[] = [];
                const invitedWs: Workspace[] = [];

                if (userData?.workspaces && userData.workspaces.length > 0) {
                    for (const wsId of userData.workspaces) {
                        const wsDoc = await getDoc(doc(db, 'workspaces', wsId));
                        if (wsDoc.exists()) {
                            ownedWs.push({ id: wsDoc.id, ...wsDoc.data() } as Workspace);
                        }
                    }
                }

                const userEmail = user.email || '';
                const invitesQuery = query(
                    collection(db, 'workspaces'),
                    where(`members.${userEmail}`, '!=', null)
                );
                const invitesSnap = await getDocs(invitesQuery);
                invitesSnap.forEach(doc => {
                    const wsData = doc.data();
                    const member = wsData.members?.[userEmail];
                    if (member) {
                        invitedWs.push({ id: doc.id, ...wsData } as Workspace);
                    }
                });

                setWorkspaces(ownedWs);
                setInvitedWorkspaces(invitedWs);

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
                setActiveWorkspaceId(user.uid);
            } finally {
                setLoading(false);
            }
        };

        loadWorkspaces();
    }, [user]);

    const switchWorkspace = (workspaceId: string) => {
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
        await updateDoc(doc(db, 'workspaces', workspaceId), updates);
        setWorkspaces(workspaces.map(w =>
            w.id === workspaceId ? { ...w, ...updates } : w
        ));
        setInvitedWorkspaces(invitedWorkspaces.map(w =>
            w.id === workspaceId ? { ...w, ...updates } : w
        ));
    };

    const addMember = async (workspaceId: string, email: string, role: WorkspaceRole, permissions?: any) => {
        const member: WorkspaceMember = {
            userId: email, // Temporary until they join and assign their UID
            email,
            role,
            joinedAt: Date.now(),
            ...(permissions && { permissions })
        };

        const allWorkspaces = [...workspaces, ...invitedWorkspaces];
        const workspace = allWorkspaces.find(w => w.id === workspaceId);
        if (workspace) {
            const updatedMembers = { ...workspace.members, [email]: member };
            await updateWorkspace(workspaceId, { members: updatedMembers });
        }
    };

    const removeMember = async (workspaceId: string, userId: string) => {
        const allWorkspaces = [...workspaces, ...invitedWorkspaces];
        const workspace = allWorkspaces.find(w => w.id === workspaceId);
        if (workspace) {
            const { [userId]: _, ...remainingMembers } = workspace.members;
            await updateWorkspace(workspaceId, { members: remainingMembers });
        }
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
            isOwner,
            isEditor,
            currentUserRole,
            invitedWorkspaces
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
