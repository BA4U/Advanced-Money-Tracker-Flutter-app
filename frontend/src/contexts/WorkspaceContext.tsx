import { createContext, useContext, useState, useEffect, type ReactNode } from 'react';
import { addDoc, arrayRemove, arrayUnion, collection, deleteField, doc, getDoc, getDocs, increment, query, setDoc, updateDoc, where, writeBatch } from 'firebase/firestore';
import { db } from '../lib/firebase';
import { useAuth } from '../hooks/useAuth';
import { createNotification } from '../services/notificationService';
import type { WorkspaceInvite, Workspace, WorkspaceMember, WorkspacePermissions, WorkspaceRole } from '../types/workspace';

interface WorkspaceContextType {
    workspaces: Workspace[];
    activeWorkspace: Workspace | null;
    activeWorkspaceId: string | null;
    loading: boolean;
    switchWorkspace: (workspaceId: string) => void;
    updateWorkspace: (workspaceId: string, updates: Partial<Workspace>) => Promise<void>;
    addMember: (workspaceId: string, memberEmail: string, role: WorkspaceRole, permissions?: WorkspacePermissions) => Promise<WorkspaceInvite>;
    removeMember: (workspaceId: string, userId: string) => Promise<void>;
    leaveWorkspace: (workspaceId: string) => Promise<void>;
    acceptWorkspaceInvitation: (inviteReference: string) => Promise<string>;
    isOwner: boolean;
    isEditor: boolean;
    currentUserRole: WorkspaceRole | null;
    invitedWorkspaces: Workspace[];
    pendingWorkspaceInvites: WorkspaceInvite[];
    sentWorkspaceInvites: WorkspaceInvite[];
    resendInvitation: (inviteId: string) => Promise<void>;
    updateInvitation: (inviteId: string, updates: Partial<WorkspaceInvite>) => Promise<void>;
    cancelInvitation: (inviteId: string) => Promise<void>;
    updateMemberRole: (workspaceId: string, memberId: string, newRole: WorkspaceRole) => Promise<void>;
}

const WorkspaceContext = createContext<WorkspaceContextType | null>(null);

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function normalizeEmail(value?: string | null): string {
    return (value || '').trim().toLowerCase();
}

const DEFAULT_PERMISSIONS: WorkspacePermissions = {
    transactions: true,
    goals: true,
    budgets: true,
    loans: true
};

function derivePermissions(role: WorkspaceRole, invitePermissions?: WorkspacePermissions): WorkspacePermissions {
    if (role === 'admin') return { ...DEFAULT_PERMISSIONS };
    return invitePermissions ? { ...invitePermissions } : { ...DEFAULT_PERMISSIONS };
}

export function WorkspaceProvider({ children }: { children: ReactNode }) {
    const { user } = useAuth();
    const [workspaces, setWorkspaces] = useState<Workspace[]>([]);
    const [invitedWorkspaces, setInvitedWorkspaces] = useState<Workspace[]>([]);
    const [pendingLegacyInvitedWorkspaces, setPendingLegacyInvitedWorkspaces] = useState<Workspace[]>([]);
    const [pendingWorkspaceInvites, setPendingWorkspaceInvites] = useState<WorkspaceInvite[]>([]);
    const [sentWorkspaceInvites, setSentWorkspaceInvites] = useState<WorkspaceInvite[]>([]);
    const [activeWorkspaceId, setActiveWorkspaceId] = useState<string | null>(null);
    const [loading, setLoading] = useState(true);

    const fetchPendingInvitesForWorkspace = async (workspaceId: string): Promise<WorkspaceInvite[]> => {
        try {
            const sentQuery = query(
                collection(db, 'workspace_invites'),
                where('workspaceId', '==', workspaceId)
            );
            const snap = await getDocs(sentQuery);
            const invites = snap.docs
                .map(doc => ({
                    id: doc.id,
                    ...doc.data()
                } as WorkspaceInvite))
                .filter(invite => invite.status !== 'revoked');
            setSentWorkspaceInvites(invites);
            return invites;
        } catch (err) {
            console.warn('[Workspace] Failed to fetch pending invites:', err);
            setSentWorkspaceInvites([]);
            return [];
        }
    };

    const activeWorkspace = [...workspaces, ...invitedWorkspaces].find(w => w.id === activeWorkspaceId) || null;

    const getWorkspaceMemberRole = (workspace: Workspace | null | undefined): WorkspaceRole | null => {
        if (!workspace || !user) return null;
        const userEmail = user.email || '';
        const role = workspace.members?.[user.uid]?.role
            || (userEmail ? workspace.members?.[userEmail]?.role : undefined)
            || null;
        // Default to 'viewer' if role is missing but member exists (safe fallback)
        if (!role && (workspace.members?.[user.uid] || (userEmail && workspace.members?.[userEmail]))) {
            return 'viewer';
        }
        return role;
    };

    const canManageWorkspace = (workspace: Workspace | null | undefined): boolean => {
        if (!workspace || !user) return false;
        if (workspace.ownerId === user.uid) return true;
        // Legacy fallback: some old documents may represent ownership via membership role.
        return getWorkspaceMemberRole(workspace) === 'owner';
    };

    const canAdminWorkspace = (workspace: Workspace | null | undefined): boolean => {
        if (canManageWorkspace(workspace)) return true;
        return getWorkspaceMemberRole(workspace) === 'admin';
    };

    const isOwner = canManageWorkspace(activeWorkspace);
    const userRole = getWorkspaceMemberRole(activeWorkspace);
    const isEditor = isOwner || userRole === 'admin' || userRole === 'editor';
    const currentUserRole = isOwner ? 'owner' : (userRole || null);

    useEffect(() => {
        if (!user) {
            setWorkspaces([]);
            setInvitedWorkspaces([]);
            setPendingLegacyInvitedWorkspaces([]);
            setPendingWorkspaceInvites([]);
            setSentWorkspaceInvites([]);
            setActiveWorkspaceId(null);
            setLoading(false);
            return;
        }

        const loadWorkspaces = async () => {
            try {
                const userDoc = await getDoc(doc(db, 'users', user.uid));
                const userData = userDoc.data();
                const userEmail = normalizeEmail(user.email);
                
                console.log('[WorkspaceContext] ===== LOADING WORKSPACES =====');
                console.log('[WorkspaceContext] User:', user.uid, user.email);
                console.log('[WorkspaceContext] User data workspaces:', userData?.workspaces);
                console.log('[WorkspaceContext] User data acceptedWorkspaceInvites:', userData?.acceptedWorkspaceInvites);
                console.log('[WorkspaceContext] Normalized email:', userEmail);

                const ownedWs: Workspace[] = [];
                const invitedWs: Workspace[] = [];
                const pendingEmailInvites: WorkspaceInvite[] = [];
                const workspaceIds = new Set<string>();

                // Helper to safely add workspace
                const addWorkspace = (workspace: Workspace, isPending: boolean) => {
                    if (!workspace?.id) {
                        console.warn('[WorkspaceContext] Skipping workspace with no ID:', workspace);
                        return;
                    }
                    if (workspaceIds.has(workspace.id)) {
                        console.log('[WorkspaceContext] Skipping duplicate workspace:', workspace.id);
                        return;
                    }
                    workspaceIds.add(workspace.id);
                    if (isPending) {
                        pendingEmailInvites.push({} as WorkspaceInvite); // placeholder for pending
                    } else {
                        invitedWs.push(workspace);
                        console.log('[WorkspaceContext] Added workspace:', workspace.id, workspace.name);
                    }
                };

                // 1. Fetch Owned Workspaces
                if (userData?.workspaces && userData.workspaces.length > 0) {
                    console.log('[WorkspaceContext] Fetching owned workspaces:', userData.workspaces);
                    for (const wsId of userData.workspaces) {
                        try {
                            const wsDoc = await getDoc(doc(db, 'workspaces', wsId));
                            if (wsDoc.exists()) {
                                const workspace = { id: wsDoc.id, ...wsDoc.data() } as Workspace;
                                ownedWs.push(workspace);
                                if (workspace.id) workspaceIds.add(workspace.id);
                                console.log('[WorkspaceContext] Found owned workspace:', workspace.id, workspace.name);
                            }
                        } catch (err) {
                            console.warn('[WorkspaceContext] Failed to fetch owned workspace:', wsId, err);
                        }
                    }
                }

                // 2. PRIMARY METHOD: Query ALL workspace_invites by email
                // This is the most reliable way to find all workspaces
                if (userEmail) {
                    console.log('[WorkspaceContext] Querying workspace_invites for email:', userEmail);
                    try {
                        const allInvitesQuery = query(
                            collection(db, 'workspace_invites'),
                            where('email', '==', userEmail)
                        );
                        const allInvitesSnap = await getDocs(allInvitesQuery);
                        
                        console.log('[WorkspaceContext] Found total invites:', allInvitesSnap.docs.length);
                        
                        const workspaceIdsFromInvites = new Set<string>();
                        const pendingInvites: WorkspaceInvite[] = [];
                        
                        allInvitesSnap.docs.forEach(doc => {
                            const data = doc.data();
                            if (data.workspaceId) {
                                workspaceIdsFromInvites.add(data.workspaceId);
                            }
                            if (data.status === 'pending') {
                                pendingInvites.push({
                                    id: doc.id,
                                    ...(data as Omit<WorkspaceInvite, 'id'>),
                                });
                            }
                        });

                        console.log('[WorkspaceContext] Workspace IDs from invites:', [...workspaceIdsFromInvites]);
                        console.log('[WorkspaceContext] Pending invites:', pendingInvites.length);

                        // Fetch each workspace from invites
                        for (const wsId of workspaceIdsFromInvites) {
                            if (workspaceIds.has(wsId)) {
                                console.log('[WorkspaceContext] Workspace already loaded:', wsId);
                                continue;
                            }
                            
                            try {
                                console.log('[WorkspaceContext] Fetching workspace from invite:', wsId);
                                const wsDoc = await getDoc(doc(db, 'workspaces', wsId));
                                if (wsDoc.exists()) {
                                    const workspace = { id: wsDoc.id, ...wsDoc.data() } as Workspace;
                                    
                                    // Check if user is a member with accepted status
                                    const members = workspace.members || {};
                                    const memberByUid = members[user.uid];
                                    const memberByEmail = members[userEmail];
                                    const member = memberByUid || memberByEmail;
                                    
                                    console.log('[WorkspaceContext] Workspace members check:', {
                                        wsId,
                                        memberByUid: memberByUid?.status,
                                        memberByEmail: memberByEmail?.status,
                                        hasMember: !!member
                                    });
                                    
                                    if (workspace.name) {
                                        // Include owner implicitly
                                        const isOwner = workspace.ownerId === user.uid;
                                        
                                        if (isOwner) {
                                            addWorkspace(workspace, false);
                                        } else if (member && (member.status === 'accepted' || !member.status)) {
                                            addWorkspace(workspace, false);
                                        } else if (!member) {
                                            // User was invited but not yet added as member - check if invite is accepted
                                            const inviteDoc = allInvitesSnap.docs.find(d => d.data().workspaceId === wsId);
                                            if (inviteDoc && inviteDoc.data().status === 'accepted') {
                                                console.log('[WorkspaceContext] Adding workspace from accepted invite (not yet member):', wsId);
                                                addWorkspace(workspace, false);
                                            }
                                        }
                                    } else {
                                        console.warn('[WorkspaceContext] Workspace has no name, skipping:', wsId);
                                    }
                                } else {
                                    console.warn('[WorkspaceContext] Workspace document does not exist:', wsId);
                                }
                            } catch (err) {
                                console.warn('[WorkspaceContext] Failed to fetch workspace:', wsId, err);
                            }
                        }

                        // Set pending invites
                        pendingEmailInvites.push(...pendingInvites);
                        
                    } catch (err) {
                        console.error('[WorkspaceContext] Failed to query workspace_invites:', err);
                    }
                }

                // 3. Fallback: Query by acceptedWorkspaceInvites array
                if (userData?.acceptedWorkspaceInvites && userData.acceptedWorkspaceInvites.length > 0) {
                    console.log('[WorkspaceContext] Fetching from acceptedWorkspaceInvites:', userData.acceptedWorkspaceInvites);
                    for (const wsId of userData.acceptedWorkspaceInvites) {
                        if (workspaceIds.has(wsId)) continue;
                        try {
                            const wsDoc = await getDoc(doc(db, 'workspaces', wsId));
                            if (wsDoc.exists()) {
                                const workspace = { id: wsDoc.id, ...wsDoc.data() } as Workspace;
                                addWorkspace(workspace, false);
                            }
                        } catch (err) {
                            console.warn('[WorkspaceContext] Failed to fetch workspace from acceptedWorkspaceInvites:', wsId, err);
                        }
                    }
                }

                console.log('[WorkspaceContext] ===== WORKSPACE LOADING COMPLETE =====');
                console.log('[WorkspaceContext] Owned:', ownedWs.length, ownedWs.map(w => w.name));
                console.log('[WorkspaceContext] Invited:', invitedWs.length, invitedWs.map(w => w.name));
                console.log('[WorkspaceContext] Pending:', pendingEmailInvites.length);
                console.log('[WorkspaceContext] All workspace IDs:', [...workspaceIds]);

                setWorkspaces(ownedWs);
                setInvitedWorkspaces(invitedWs);
                setPendingWorkspaceInvites(pendingEmailInvites);

                const lastActive = userData?.lastActiveWorkspace;
                const allActiveChoices = [...ownedWs, ...invitedWs];
                let resolvedWorkspaceId = null;

                if (lastActive && allActiveChoices.find(w => w.id === lastActive)) {
                    resolvedWorkspaceId = lastActive;
                } else if (ownedWs.length > 0 && ownedWs[0].id) {
                    resolvedWorkspaceId = ownedWs[0].id;
                } else if (invitedWs.length > 0 && invitedWs[0].id) {
                    resolvedWorkspaceId = invitedWs[0].id;
                } else {
                    const ownerMember: WorkspaceMember = {
                        userId: user.uid,
                        email: user.email || '',
                        displayName: user.displayName || '',
                        role: 'owner',
                        joinedAt: Date.now(),
                        status: 'accepted'
                    };
                    const defaultWorkspace: Workspace = {
                        id: user.uid,
                        name: 'Personal Workspace',
                        ownerId: user.uid,
                        members: { [user.uid]: ownerMember },
                        createdAt: Date.now()
                    };
                    await setDoc(doc(db, 'workspaces', user.uid), defaultWorkspace);
                    await setDoc(doc(db, 'users', user.uid), {
                        workspaces: [user.uid],
                        lastActiveWorkspace: user.uid
                    }, { merge: true });
                    ownedWs.push(defaultWorkspace);
                    setWorkspaces([...ownedWs]);
                    resolvedWorkspaceId = user.uid;
                }

                setActiveWorkspaceId(resolvedWorkspaceId);

                // 4. Fetch Sent Invitations for Active Workspace
                if (resolvedWorkspaceId) {
                    await fetchPendingInvitesForWorkspace(resolvedWorkspaceId);
                } else {
                    setSentWorkspaceInvites([]);
                }
            } catch (err) {
                console.error('Error loading workspaces:', err);
                const ownerMember: WorkspaceMember = {
                    userId: user.uid,
                    email: user.email || '',
                    displayName: user.displayName || '',
                    role: 'owner',
                    joinedAt: Date.now(),
                    status: 'accepted'
                };
                const defaultWorkspace: Workspace = {
                    id: user.uid,
                    name: 'Personal Workspace',
                    ownerId: user.uid,
                    members: { [user.uid]: ownerMember },
                    createdAt: Date.now()
                };
                setWorkspaces([defaultWorkspace]);
                setInvitedWorkspaces([]);
                setPendingLegacyInvitedWorkspaces([]);
                setPendingWorkspaceInvites([]);
                setSentWorkspaceInvites([]);
                setActiveWorkspaceId(user.uid);
            } finally {
                setLoading(false);
            }
        };

        loadWorkspaces();
    }, [user]);

    const switchWorkspace = (workspaceId: string) => {
        const accessibleWorkspaceIds = new Set(
            [...workspaces, ...invitedWorkspaces, ...(user ? [{ id: user.uid }] as Workspace[] : [])]
                .map(w => w.id)
                .filter((id): id is string => Boolean(id))
        );

        if (!accessibleWorkspaceIds.has(workspaceId)) return;

        setActiveWorkspaceId(workspaceId);
        if (user) {
            setDoc(doc(db, 'users', user.uid), {
                lastActiveWorkspace: workspaceId
            }, { merge: true }).catch(() => { });

            // Refresh sent invites for the newly active workspace
            fetchPendingInvitesForWorkspace(workspaceId);
        }
    };


    const updateWorkspace = async (workspaceId: string, updates: Partial<Workspace>) => {
        if (!user) throw new Error('Must be logged in');
        const allKnownWorkspaces = [...workspaces, ...invitedWorkspaces, ...pendingLegacyInvitedWorkspaces];
        const currentWorkspace = allKnownWorkspaces.find(w => w.id === workspaceId);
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
        setPendingLegacyInvitedWorkspaces(pendingLegacyInvitedWorkspaces.map(w =>
            w.id === workspaceId ? { ...w, ...updatesWithOwnerId } : w
        ));
    };

    const addMember = async (workspaceId: string, memberEmail: string, role: WorkspaceRole, permissions?: WorkspacePermissions): Promise<WorkspaceInvite> => {
        if (!user) throw new Error('Must be logged in');
        if (role === 'owner') throw new Error('Owner role cannot be assigned through invitations.');

        const normalizedEmail = normalizeEmail(memberEmail);
        if (!EMAIL_REGEX.test(normalizedEmail)) {
            throw new Error('Enter a valid email address.');
        }
        if (normalizedEmail === normalizeEmail(user.email)) {
            throw new Error('You cannot invite yourself.');
        }
        
        // Validate email domain to prevent fake invites
        const emailDomain = normalizedEmail.split('@')[1];
        const knownEmailDomains = ['gmail.com', 'yahoo.com', 'hotmail.com', 'outlook.com', 'icloud.com', 'protonmail.com', 'mail.com'];
        if (!knownEmailDomains.includes(emailDomain) && !emailDomain.includes('.')) {
            throw new Error('Please enter a valid email address.');
        }
        
        // Check if email exists in users collection to prevent fake invitations
        try {
            const userQuery = query(collection(db, 'users'), where('email', '==', normalizedEmail));
            const userSnapshot = await getDocs(userQuery);
            if (userSnapshot.empty) {
                // Email doesn't exist in the system - check if it's a disposable email
                const knownDisposableDomains = ['temp-mail.org', 'guerrillamail.com', 'mailinator.com', 'tempmail.net'];
                if (knownDisposableDomains.includes(emailDomain) || emailDomain.includes('temp')) {
                    throw new Error('This email appears to be disposable or temporary. Please use a permanent email address.');
                }
                throw new Error('This email address does not exist in our system. Please verify the email is correct.');
            }
        } catch (error) {
            // If validation fails, don't create the invitation
            console.warn('[Invite] Email validation failed:', error);
            throw new Error('Unable to validate email. Please try again or use a different email.');
        }

        const allKnownWorkspaces = [...workspaces, ...invitedWorkspaces, ...pendingLegacyInvitedWorkspaces];
        const workspace = allKnownWorkspaces.find(w => w.id === workspaceId);
        if (!workspace) throw new Error('Workspace not found.');
        if (!canAdminWorkspace(workspace)) throw new Error('Only workspace admins can invite members.');

        // Self-heal: ensure workspace document in Firestore has ownerId set.
        // Older workspace docs might be missing ownerId, which causes
        // the Firestore security rule canInviteForWorkspace() to deny invite creation.
        try {
            if (canManageWorkspace(workspace)) {
                const wsDocRef = doc(db, 'workspaces', workspaceId);
                const wsDocSnap = await getDoc(wsDocRef);
                if (wsDocSnap.exists()) {
                    const wsData = wsDocSnap.data();
                    if (!wsData.ownerId || wsData.ownerId !== user.uid) {
                        console.log('[Invite] Fixing missing/stale ownerId on workspace', workspaceId);
                        await setDoc(wsDocRef, { ownerId: user.uid }, { merge: true });
                    }
                } else {
                    // Workspace doc doesn't exist in Firestore yet - create it
                    console.log('[Invite] Workspace doc missing in Firestore, creating it:', workspaceId);
                    await setDoc(doc(db, 'workspaces', workspaceId), {
                        ...workspace,
                        ownerId: user.uid
                    });
                }
            }
        } catch (healError) {
            console.warn('[Invite] Could not verify/fix workspace ownerId:', healError);
        }

        const memberAlreadyExists = Object.values(workspace.members || {}).some(member =>
            normalizeEmail(member.email) === normalizedEmail
        );
        if (memberAlreadyExists) {
            throw new Error('This user is already a member of the workspace.');
        }

        // Member Limit Check by Tier
        const currentMemberCount = Object.keys(workspace.members || {}).length;
        const userDocRef = doc(db, 'users', user.uid);
        const userDocSnap = await getDoc(userDocRef);
        const userData = userDocSnap.exists() ? userDocSnap.data() : {};
        const tier = userData.tier || 'free';
        const maxMembers = tier === 'pro' ? 100 : tier === 'premium' ? 50 : 2;
        if (currentMemberCount >= maxMembers) {
            const planUpgrade = tier === 'free' ? 'Savvy or Pro Max' : 'Pro Max';
            throw new Error(`Member limit reached (${currentMemberCount}/${maxMembers}). Upgrade to ${planUpgrade} to add more members.`);
        }

        // Workspace-wide daily invite cap for Premium (max 5/day to save email credits)
        if (tier === 'premium') {
            const wsDocRef = doc(db, 'workspaces', workspaceId);
            const wsDocSnap = await getDoc(wsDocRef);
            const wsData = wsDocSnap.exists() ? wsDocSnap.data() : {};
            const todayDateStr = new Date().toISOString().split('T')[0];
            const storedDate = wsData.dailyInviteDate || '';
            let dailyCount = wsData.dailyInviteCount || 0;

            if (storedDate !== todayDateStr) {
                await setDoc(wsDocRef, { dailyInviteCount: 1, dailyInviteDate: todayDateStr }, { merge: true });
            } else if (dailyCount >= 5) {
                throw new Error('Daily invite limit reached (max 5/day). Try again tomorrow.');
            } else {
                await updateDoc(wsDocRef, { dailyInviteCount: increment(1) });
            }
        }

        const inviteLogs = userData.inviteSentLogs || {};
        const logKey = `${normalizedEmail}_${workspaceId}`;
        const log = inviteLogs[logKey] || { count: 0, lastSent: 0 };
        const nowNano = Date.now();
        const lastSentDate = new Date(log.lastSent).toDateString();
        const todayDate = new Date(nowNano).toDateString();

        if (lastSentDate === todayDate && log.count >= 3) {
            throw new Error('Daily invitation limit reached for this user (max 3/day). Please try again tomorrow.');
        }

        // Update invite logs
        const newCount = lastSentDate === todayDate ? log.count + 1 : 1;
        await setDoc(userDocRef, {
            inviteSentLogs: {
                ...inviteLogs,
                [logKey]: { count: newCount, lastSent: nowNano }
            }
        }, { merge: true });

        // Check for any existing invite to this email for this workspace
        // First check if user already accepted
        const existingAcceptedQuery = query(
            collection(db, 'workspace_invites'),
            where('workspaceId', '==', workspaceId),
            where('email', '==', normalizedEmail),
            where('status', '==', 'accepted')
        );
        const existingAcceptedSnap = await getDocs(existingAcceptedQuery);
        if (!existingAcceptedSnap.empty) {
            throw new Error('This user has already accepted an invitation to this workspace.');
        }

        // Check for any pending invite to this email for this workspace (regardless of who sent it)
        const existingInviteQuery = query(
            collection(db, 'workspace_invites'),
            where('workspaceId', '==', workspaceId),
            where('email', '==', normalizedEmail),
            where('status', 'in', ['pending', 'superseded'])
        );
        const existingInviteSnap = await getDocs(existingInviteQuery);

        // If pending/superseded exists, mark them as 'revoked' and create a new one
        for (const d of existingInviteSnap.docs) {
            await setDoc(d.ref, { status: 'revoked' }, { merge: true });
        }

        const inviterName = user.displayName?.trim() || user.email?.split('@')[0] || 'Workspace owner';
        const invitePermissions = derivePermissions(role, permissions);
        const invitePayload: Omit<WorkspaceInvite, 'id'> = {
            workspaceId,
            workspaceName: workspace.name,
            email: normalizedEmail,
            role,
            invitedBy: user.uid,
            invitedByName: inviterName,
            status: 'pending',
            createdAt: Date.now(),
            permissions: invitePermissions
        };

        console.log('[Invite Debug] Step 2: Creating invite document...', JSON.stringify(invitePayload));
        const inviteRef = await addDoc(collection(db, 'workspace_invites'), invitePayload);
        console.log('[Invite Debug] Step 2 PASSED - invite created:', inviteRef.id);
        const createdInvite: WorkspaceInvite = { id: inviteRef.id, ...invitePayload };
        if (workspaceId === activeWorkspaceId) {
            setSentWorkspaceInvites(prev => {
                const alreadyPresent = prev.some(inv => inv.id === inviteRef.id);
                if (alreadyPresent) return prev;
                return [...prev, createdInvite];
            });
        }

        try {
            console.log('[Invite Debug] Step 3: Looking up invitee user...');
            const inviteeQuery = query(collection(db, 'users'), where('email', '==', normalizedEmail));
            const inviteeSnap = await getDocs(inviteeQuery);
            console.log('[Invite Debug] Step 3 PASSED - found users:', inviteeSnap.size);
            if (!inviteeSnap.empty) {
                const inviteeUser = inviteeSnap.docs[0];
                if (inviteeUser.id !== user.uid) {
                    console.log('[Invite Debug] Step 4: Creating notification for:', inviteeUser.id);
                    await createNotification(
                        inviteeUser.id,
                        'invite',
                        `${inviterName} invited you to ${workspace.name}`,
                        `Role: ${role}. Open this notification to accept and switch workspaces.`,
                        `/settings?inviteId=${inviteRef.id}`
                    );
                    console.log('[Invite Debug] Step 4 PASSED - notification created');
                }
            }
        } catch (notificationError) {
            // Invitation should still succeed if notification delivery fails.
            console.warn('[Invite Debug] Notification failed (non-critical):', notificationError);
        }

        console.log('[Invite Debug] ALL STEPS PASSED - invite complete');

        // Keep inviter’s sent invites list in sync
        if (workspaceId === activeWorkspaceId) {
            fetchPendingInvitesForWorkspace(workspaceId);
        }

        return createdInvite;
    };

    const removeMember = async (workspaceId: string, userId: string) => {
        if (!user) throw new Error('Must be logged in');

        const allKnownWorkspaces = [...workspaces, ...invitedWorkspaces, ...pendingLegacyInvitedWorkspaces];
        const workspace = allKnownWorkspaces.find(w => w.id === workspaceId);
        if (!workspace) throw new Error('Workspace not found.');
        if (!canAdminWorkspace(workspace)) throw new Error('Only workspace admins can remove members.');
        const ownerEmailKey = user.email || '';
        if (userId === workspace.ownerId || (!workspace.ownerId && (userId === user.uid || (ownerEmailKey && userId === ownerEmailKey)))) {
            throw new Error('Owner access is immutable until explicit ownership transfer.');
        }

        const { [userId]: _, ...remainingMembers } = workspace.members;
        await updateWorkspace(workspaceId, { members: remainingMembers });
    };

    const leaveWorkspace = async (workspaceId: string) => {
        if (!user) throw new Error('Must be logged in');
        const allKnownWorkspaces = [...workspaces, ...invitedWorkspaces, ...pendingLegacyInvitedWorkspaces];
        const workspace = allKnownWorkspaces.find(w => w.id === workspaceId);
        if (!workspace) throw new Error('Workspace not found.');
        if (workspace.ownerId === user.uid) throw new Error('Owner cannot leave workspace. Transfer ownership first.');

        // Remove user's entry from workspace members using FieldValue.delete
        await updateDoc(doc(db, 'workspaces', workspaceId), {
            [`members.${user.uid}`]: deleteField(),
        });

        // Clean up user doc reference if present
        try {
            const userDocRef = doc(db, 'users', user.uid);
            const userDocSnap = await getDoc(userDocRef);
            if (userDocSnap.exists()) {
                const userData = userDocSnap.data();
                const accepted = userData.acceptedWorkspaceInvites || [];
                if (accepted.includes(workspaceId)) {
                    await updateDoc(userDocRef, {
                        acceptedWorkspaceInvites: arrayRemove(workspaceId),
                    });
                }
            }
        } catch (_) {}

        // If leaving active workspace, switch to personal
        if (activeWorkspaceId === workspaceId) {
            await setDoc(doc(db, 'users', user.uid), { lastActiveWorkspace: user.uid }, { merge: true });
        }

        // Update local state: remove workspace from lists and switch to personal if active
        setWorkspaces(prev => prev.filter(w => w.id !== workspaceId));
        setInvitedWorkspaces(prev => prev.filter(w => w.id !== workspaceId));
        setPendingLegacyInvitedWorkspaces(prev => prev.filter(w => w.id !== workspaceId));
        if (activeWorkspaceId === workspaceId) {
            setActiveWorkspaceId(user.uid);
        }
    };

    const acceptWorkspaceInvitation = async (inviteReference: string): Promise<string> => {
        if (!user) throw new Error('Must be logged in');
        const currentUserEmail = normalizeEmail(user.email);
        if (!currentUserEmail) {
            throw new Error('Your account must have an email address to accept invitations.');
        }

        let invite = pendingWorkspaceInvites.find(item => item.id === inviteReference) || null;

        // Helper: fetch invite by document id
        const fetchInviteById = async (id: string) => {
            const inviteDoc = await getDoc(doc(db, 'workspace_invites', id));
            if (inviteDoc.exists()) {
                return { id: inviteDoc.id, ...(inviteDoc.data() as Omit<WorkspaceInvite, 'id'>) } as WorkspaceInvite;
            }
            return null;
        };

        // Helper: fetch invite by workspaceId + email (handles legacy links that pass workspaceId instead of inviteId)
        const fetchInviteByWorkspaceAndEmail = async (workspaceId: string) => {
            const inviteQuery = query(
                collection(db, 'workspace_invites'),
                where('workspaceId', '==', workspaceId),
                where('email', '==', currentUserEmail),
                where('status', '==', 'pending')
            );
            const snap = await getDocs(inviteQuery);
            if (!snap.empty) {
                const inviteDoc = snap.docs[0];
                return { id: inviteDoc.id, ...(inviteDoc.data() as Omit<WorkspaceInvite, 'id'>) } as WorkspaceInvite;
            }
            return null;
        };

        if (!invite) {
            try {
                invite = await fetchInviteById(inviteReference);
            } catch {
                // ignore
            }
        }

        // If still not found, treat reference as workspaceId and look up by email
        if (!invite) {
            try {
                invite = await fetchInviteByWorkspaceAndEmail(inviteReference);
            } catch {
                // ignore
            }
        }

        if (invite) {
            if (normalizeEmail(invite.email) !== currentUserEmail) {
                throw new Error('This invitation was sent to a different email address.');
            }

            // If already fully accepted, just switch to the workspace.
            if (invite.status === 'accepted') {
                const workspaceDoc = await getDoc(doc(db, 'workspaces', invite.workspaceId));
                if (workspaceDoc.exists()) {
                    const acceptedWorkspace = { id: workspaceDoc.id, ...workspaceDoc.data() } as Workspace;
                    setPendingWorkspaceInvites(prev => prev.filter(item => item.id !== invite!.id));
                    setInvitedWorkspaces(prev => {
                        if (prev.some(ws => ws.id === acceptedWorkspace.id)) return prev;
                        return [...prev, acceptedWorkspace];
                    });
                    setActiveWorkspaceId(invite.workspaceId);
                    return invite.workspaceId;
                }
            }

            if (invite.status !== 'pending') {
                throw new Error('This invitation is no longer active.');
            }

            const joinedAt = Date.now();
            const memberPermissions = derivePermissions(invite.role, invite.permissions);
            const member: WorkspaceMember = {
                userId: user.uid,
                email: currentUserEmail,
                displayName: user.displayName || currentUserEmail.split('@')[0] || 'User',
                invitedBy: invite.invitedBy,
                invitedByName: invite.invitedByName,
                inviteId: invite.id,
                role: invite.role,
                joinedAt,
                status: 'accepted',
                permissions: memberPermissions
            };

            // Use a batch write so all three updates succeed or fail together.
            const batch = writeBatch(db);

            // First, fetch current workspace to preserve existing members
            const currentWorkspaceDoc = await getDoc(doc(db, 'workspaces', invite.workspaceId));
            const currentWorkspace = currentWorkspaceDoc.exists() ? currentWorkspaceDoc.data() : {};
            const currentMembers = currentWorkspace.members || {};

            // 1. Add member to workspace (merge preserves existing members)
            batch.set(doc(db, 'workspaces', invite.workspaceId), {
                members: { ...currentMembers, [user.uid]: member }
            }, { merge: true });

            // 2. Mark invite as accepted
            batch.set(doc(db, 'workspace_invites', invite.id!), {
                status: 'accepted',
                acceptedAt: joinedAt,
                acceptedBy: user.uid
            }, { merge: true });

            // 3. Record acceptance on user document
            batch.set(doc(db, 'users', user.uid), {
                acceptedWorkspaceInvites: arrayUnion(invite.workspaceId),
                lastActiveWorkspace: invite.workspaceId
            }, { merge: true });

            await batch.commit();

            const workspaceDoc = await getDoc(doc(db, 'workspaces', invite.workspaceId));
            if (!workspaceDoc.exists()) {
                throw new Error('Workspace not found.');
            }

            const acceptedWorkspace = { id: workspaceDoc.id, ...workspaceDoc.data() } as Workspace;
            setPendingWorkspaceInvites(prev => prev.filter(item => item.id !== invite!.id));
            setPendingLegacyInvitedWorkspaces(prev => prev.filter(ws => ws.id !== invite!.workspaceId));
            setInvitedWorkspaces(prev => {
                const existingIndex = prev.findIndex(ws => ws.id === acceptedWorkspace.id);
                if (existingIndex >= 0) {
                    const next = [...prev];
                    next[existingIndex] = acceptedWorkspace;
                    return next;
                }
                return [...prev, acceptedWorkspace];
            });
            setActiveWorkspaceId(invite.workspaceId);
            await fetchPendingInvitesForWorkspace(invite.workspaceId);
            return invite.workspaceId;
        }

        // Legacy fallback for old notifications that passed workspaceId.
        const legacyWorkspaceId = inviteReference;
        const legacyWorkspace = pendingLegacyInvitedWorkspaces.find(ws => ws.id === legacyWorkspaceId)
            || invitedWorkspaces.find(ws => ws.id === legacyWorkspaceId);
        if (!legacyWorkspace) throw new Error('Invitation not found.');

        if (invitedWorkspaces.some(ws => ws.id === legacyWorkspaceId)) {
            setActiveWorkspaceId(legacyWorkspaceId);
            return legacyWorkspaceId;
        }

        await setDoc(doc(db, 'users', user.uid), {
            acceptedWorkspaceInvites: arrayUnion(legacyWorkspaceId),
            lastActiveWorkspace: legacyWorkspaceId
        }, { merge: true });

        setPendingLegacyInvitedWorkspaces(prev => prev.filter(ws => ws.id !== legacyWorkspaceId));
        setInvitedWorkspaces(prev => {
            if (prev.some(ws => ws.id === legacyWorkspaceId)) return prev;
            return [...prev, legacyWorkspace];
        });
        setActiveWorkspaceId(legacyWorkspaceId);
        await fetchPendingInvitesForWorkspace(legacyWorkspaceId);
        return legacyWorkspaceId;
    };

    const resendInvitation = async (inviteId: string) => {
        const inviteRef = doc(db, 'workspace_invites', inviteId);
        const inviteSnap = await getDoc(inviteRef);
        if (!inviteSnap.exists()) throw new Error('Invite not found');
        const inviteData = inviteSnap.data() as WorkspaceInvite;

        // Update timestamp for resend visibility
        await setDoc(inviteRef, { createdAt: Date.now() }, { merge: true });

        // Trigger notification again
        const inviteeQuery = query(collection(db, 'users'), where('email', '==', inviteData.email));
        const inviteeSnap = await getDocs(inviteeQuery);
        if (!inviteeSnap.empty) {
            const inviteeUser = inviteeSnap.docs[0];
            const inviterName = user?.displayName || user?.email?.split('@')[0] || 'A team member';
            await createNotification(
                inviteeUser.id,
                'invite',
                `${inviterName} resent an invite to join ${inviteData.workspaceName}`,
                `Role: ${inviteData.role}. Accept now.`,
                `/settings?inviteId=${inviteId}`
            );
        }

        // Refresh list
        if (activeWorkspaceId) {
            await fetchPendingInvitesForWorkspace(activeWorkspaceId);
        }
    };

    const updateInvitation = async (inviteId: string, updates: Partial<WorkspaceInvite>) => {
        const inviteRef = doc(db, 'workspace_invites', inviteId);
        await setDoc(inviteRef, updates, { merge: true });

        // Refresh list
        if (activeWorkspaceId) {
            await fetchPendingInvitesForWorkspace(activeWorkspaceId);
        }
    };

    const cancelInvitation = async (inviteId: string) => {
        const inviteRef = doc(db, 'workspace_invites', inviteId);
        await setDoc(inviteRef, { status: 'revoked' }, { merge: true });

        setSentWorkspaceInvites(prev => prev.filter(inv => inv.id !== inviteId));

        // Also refresh the workspace list
        if (activeWorkspaceId) {
            await fetchPendingInvitesForWorkspace(activeWorkspaceId);
        }
    };

    const updateMemberRole = async (workspaceId: string, memberId: string, newRole: WorkspaceRole): Promise<void> => {
        if (!user) throw new Error('Must be authenticated');
        
        const workspaceDoc = await getDoc(doc(db, 'workspaces', workspaceId));
        if (!workspaceDoc.exists()) throw new Error('Workspace not found');
        
        const workspace = { id: workspaceDoc.id, ...workspaceDoc.data() } as Workspace;
        const currentRole = getWorkspaceMemberRole(workspace);
        const isOwner = currentRole === 'owner' || workspace.ownerId === user.uid;
        const isAdmin = currentRole === 'admin';
        
        if (!isOwner && !isAdmin) {
            throw new Error('Only owners and admins can change member roles');
        }
        
        if (memberId === workspace.ownerId) {
            throw new Error('Cannot change the owner\'s role');
        }
        
        const member = workspace.members?.[memberId];
        if (!member) throw new Error('Member not found');
        
        const updatedMembers = {
            ...workspace.members,
            [memberId]: { ...member, role: newRole }
        };
        
        await setDoc(doc(db, 'workspaces', workspaceId), { members: updatedMembers }, { merge: true });
        
        // Update local state
        setWorkspaces(prev => prev.map(ws => 
            ws.id === workspaceId ? { ...ws, members: updatedMembers } : ws
        ));
        setInvitedWorkspaces(prev => prev.map(ws => 
            ws.id === workspaceId ? { ...ws, members: updatedMembers } : ws
        ));
        setPendingLegacyInvitedWorkspaces(prev => prev.map(ws => 
            ws.id === workspaceId ? { ...ws, members: updatedMembers } : ws
        ));
    };

    return (
        <WorkspaceContext.Provider value={{
            workspaces: [...workspaces, ...invitedWorkspaces],
            activeWorkspace,
            activeWorkspaceId,
            loading,
            switchWorkspace,
            updateWorkspace,
            addMember,
            removeMember,
            leaveWorkspace,
            acceptWorkspaceInvitation,
            isOwner,
            isEditor,
            currentUserRole,
            invitedWorkspaces,
            pendingWorkspaceInvites,
            sentWorkspaceInvites,
            resendInvitation,
            updateInvitation,
            cancelInvitation,
            updateMemberRole,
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
